BEGIN;

CREATE TABLE private.commerce_destination_rates (
  storefront_id uuid NOT NULL,
  organization_id uuid NOT NULL,
  region text NOT NULL CHECK (region ~ '^[A-Z]{2}$'),
  shipping_cents integer NOT NULL CHECK (shipping_cents BETWEEN 0 AND 100000),
  tax_basis_points integer NOT NULL CHECK (tax_basis_points BETWEEN 0 AND 2000),
  tax_shipping boolean NOT NULL,
  PRIMARY KEY (storefront_id,region),
  FOREIGN KEY (storefront_id,organization_id) REFERENCES public.commerce_storefronts(id,organization_id)
);

CREATE TABLE private.commerce_physical_orders (
  order_id uuid PRIMARY KEY,
  organization_id uuid NOT NULL,
  address jsonb NOT NULL CHECK (jsonb_typeof(address)='object' AND octet_length(address::text)<=2048),
  supplier_id uuid,
  supplier_shop text,
  supplier_product text,
  supplier_variant integer,
  unit_cost_cents bigint,
  FOREIGN KEY (order_id,organization_id) REFERENCES public.commerce_orders(id,organization_id),
  FOREIGN KEY (supplier_id,organization_id) REFERENCES public.commerce_suppliers(id,organization_id)
);

ALTER TABLE private.commerce_destination_rates ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.commerce_physical_orders ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.commerce_destination_rates,private.commerce_physical_orders FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.commerce_destination_rates(p_slug text,p_data jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE merchant uuid := private.commercial_org(p_slug);
  store uuid := (p_data->>'storefront')::uuid;
  region_code text := upper(p_data->>'region');
BEGIN
  IF p_data->>'operation' IN ('save','remove') THEN
    PERFORM 1 FROM public.organizations WHERE id=merchant FOR UPDATE;
    IF NOT EXISTS(SELECT 1 FROM public.commerce_storefronts WHERE id=store AND organization_id=merchant) THEN
      RAISE EXCEPTION 'Storefront unavailable';
    END IF;
    IF p_data->>'operation'='remove' THEN
      DELETE FROM private.commerce_destination_rates WHERE storefront_id=store AND organization_id=merchant AND region=region_code;
    ELSE
      INSERT INTO private.commerce_destination_rates
      VALUES(store,merchant,region_code,(p_data->>'shipping')::int,(p_data->>'tax')::int,
        coalesce(p_data->>'taxShipping'='on',false))
      ON CONFLICT(storefront_id,region) DO UPDATE SET shipping_cents=excluded.shipping_cents,
        tax_basis_points=excluded.tax_basis_points,tax_shipping=excluded.tax_shipping;
    END IF;
  ELSIF p_data->>'operation' IS DISTINCT FROM 'read' THEN
    RAISE EXCEPTION 'Unknown operation';
  END IF;
  RETURN (SELECT coalesce(jsonb_agg(to_jsonb(r)-'organization_id' ORDER BY r.region),'[]')
    FROM private.commerce_destination_rates r WHERE r.organization_id=merchant);
END;
$$;

CREATE FUNCTION public.commerce_physical_checkout(
  p_organization_id uuid,p_storefront_id uuid,p_variant_id uuid,p_quantity integer,
  p_customer_email text,p_idempotency_key uuid,p_provider_account_ref text,p_data jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
  address jsonb := p_data->'address';
  quote_only boolean := coalesce(p_data->>'quoteOnly'='true',false);
  accepted jsonb := p_data->'quote';
  product record;
  rate private.commerce_destination_rates;
  supplier record;
  cart jsonb := jsonb_build_object('variant_id',p_variant_id,'quantity',p_quantity,
    'customer_email',btrim(p_customer_email),'address',address,'quote',accepted);
  prior public.commerce_idempotency_requests;
  reservation public.commerce_checkout_reservations;
  order_id uuid := gen_random_uuid();
  subtotal bigint;
  tax bigint;
  total bigint;
  quote jsonb;
BEGIN
  IF current_setting('transaction_isolation') <> 'read committed'
    OR p_quantity IS NULL OR p_quantity NOT BETWEEN 1 AND 100
    OR p_customer_email IS NULL OR length(p_customer_email)>320
    OR btrim(p_customer_email) !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    OR p_idempotency_key IS NULL OR p_provider_account_ref IS NULL
    OR p_provider_account_ref !~ '^acct_[a-zA-Z0-9]+$'
    OR jsonb_typeof(address) IS DISTINCT FROM 'object'
    OR address->>'country' IS DISTINCT FROM 'US'
    OR coalesce(address->>'region','') !~ '^[A-Z]{2}$'
    OR coalesce(address->>'postalCode','') !~ '^[0-9]{5}(-[0-9]{4})?$'
    OR EXISTS (SELECT 1 FROM unnest(ARRAY['name','line1','city']) AS fields(key)
      WHERE coalesce(length(btrim(address->>key)),0) NOT BETWEEN 1 AND 160)
    OR octet_length(address::text)>2048
  THEN RAISE EXCEPTION 'Invalid physical checkout'; END IF;

  PERFORM 1 FROM public.organizations WHERE id=p_organization_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Organization unavailable'; END IF;
  PERFORM private.require_crm_capacity_access(p_organization_id);

  IF NOT quote_only THEN
    SELECT * INTO prior FROM public.commerce_idempotency_requests
    WHERE organization_id=p_organization_id AND storefront_id=p_storefront_id
      AND idempotency_key=p_idempotency_key AND operation='create_draft_order';
    IF FOUND THEN
      IF prior.request_payload IS DISTINCT FROM cart THEN RAISE EXCEPTION 'Checkout request changed'; END IF;
      SELECT * INTO STRICT reservation FROM public.commerce_checkout_reservations r
      WHERE r.order_id=prior.order_id AND r.organization_id=p_organization_id
        AND r.storefront_id=p_storefront_id AND r.provider_account_ref=p_provider_account_ref;
      IF EXISTS(SELECT 1 FROM private.commerce_checkout_expirations x WHERE x.order_id=prior.order_id) THEN
        RETURN to_jsonb(reservation)||jsonb_build_object('status','rejected','provider_session_ref',NULL);
      END IF;
      RETURN to_jsonb(reservation);
    END IF;
  END IF;

  SELECT v.*,c.name AS product_name,c.id AS item_id INTO product
  FROM public.commerce_variants v
  JOIN public.commerce_products p ON p.id=v.product_id AND p.organization_id=v.organization_id
  JOIN public.commerce_storefronts s ON s.id=p.storefront_id AND s.organization_id=v.organization_id
  JOIN public.catalog_items c ON c.id=p.catalog_item_id AND c.organization_id=v.organization_id
  WHERE v.id=p_variant_id AND v.organization_id=p_organization_id AND s.id=p_storefront_id
    AND s.status='active' AND p.status='active' AND c.status='published' AND v.status='active'
    AND v.availability='available' AND v.currency='USD' AND v.fulfillment_type IN ('manual','print_on_demand')
    AND v.attributes->>'supplierAvailable' IS DISTINCT FROM 'false'
  FOR SHARE OF v,p,s,c;
  IF NOT FOUND THEN RAISE EXCEPTION 'Variant unavailable'; END IF;

  SELECT * INTO rate FROM private.commerce_destination_rates
  WHERE storefront_id=p_storefront_id AND organization_id=p_organization_id AND region=address->>'region';
  IF NOT FOUND THEN RAISE EXCEPTION 'Shipping and tax configuration required for destination'; END IF;

  SELECT s.id,s.external_account_ref,m.external_product_ref,m.external_variant_ref,m.unit_cost_cents INTO supplier
  FROM public.commerce_supplier_skus m JOIN public.commerce_suppliers s
    ON s.id=m.supplier_id AND s.organization_id=m.organization_id
  WHERE product.fulfillment_type='print_on_demand' AND m.variant_id=p_variant_id AND m.organization_id=p_organization_id
    AND m.status='active' AND s.status='active' AND s.provider='printify'
    AND s.external_account_ref ~ '^[0-9]{1,18}$' AND m.external_variant_ref ~ '^[0-9]{1,9}$'
    AND NOT EXISTS (
      SELECT 1 FROM public.commerce_supplier_skus other
      JOIN public.commerce_suppliers os ON os.id=other.supplier_id AND os.organization_id=other.organization_id
      WHERE other.variant_id=m.variant_id AND other.organization_id=m.organization_id AND other.id<>m.id
        AND other.status='active' AND os.status='active' AND os.provider='printify'
    )
  ORDER BY m.id LIMIT 1 FOR SHARE OF m,s;
  IF product.fulfillment_type='print_on_demand' AND NOT FOUND THEN RAISE EXCEPTION 'Printify mapping unavailable'; END IF;

  subtotal := product.price_cents::bigint*p_quantity;
  IF subtotal NOT BETWEEN 1 AND 99999999 THEN RAISE EXCEPTION 'Invalid merchandise price'; END IF;
  tax := ((subtotal+CASE WHEN rate.tax_shipping THEN rate.shipping_cents ELSE 0 END)*rate.tax_basis_points+5000)/10000;
  total := subtotal+rate.shipping_cents+tax;
  IF total NOT BETWEEN 50 AND 99999999 THEN RAISE EXCEPTION 'Unsupported order amount'; END IF;
  quote := jsonb_build_object('subtotalCents',subtotal,'shippingCents',rate.shipping_cents,'taxCents',tax,'totalCents',total);
  IF quote_only THEN RETURN quote; END IF;
  IF accepted IS DISTINCT FROM quote THEN RETURN jsonb_build_object('status','quote_changed','quote',quote); END IF;

  INSERT INTO public.commerce_orders(id,organization_id,storefront_id,order_number,customer_email,
    customer_name,subtotal_cents,shipping_cents,tax_cents,total_cents)
  VALUES(order_id,p_organization_id,p_storefront_id,'ORD-'||order_id,btrim(p_customer_email),
    address->>'name',subtotal,rate.shipping_cents,tax,total);

  INSERT INTO public.commerce_order_items(organization_id,order_id,source_catalog_item_id,source_variant_id,product_name,
    variant_name,sku,fulfillment_type,quantity,unit_price_cents,currency,attributes_snapshot)
  VALUES(p_organization_id,order_id,product.item_id,p_variant_id,product.product_name,product.name,product.sku,
    product.fulfillment_type,p_quantity,product.price_cents,'USD',product.attributes);

  INSERT INTO private.commerce_physical_orders VALUES(order_id,p_organization_id,address,supplier.id,
    supplier.external_account_ref,supplier.external_product_ref,supplier.external_variant_ref::integer,supplier.unit_cost_cents);
  INSERT INTO public.commerce_idempotency_requests(organization_id,storefront_id,operation,idempotency_key,request_payload,order_id)
  VALUES(p_organization_id,p_storefront_id,'create_draft_order',p_idempotency_key,cart,order_id);

  INSERT INTO public.commerce_checkout_reservations(organization_id,storefront_id,order_id,provider_account_ref,currency,amount_cents)
  VALUES(p_organization_id,p_storefront_id,order_id,p_provider_account_ref,'USD',total) RETURNING * INTO reservation;
  RETURN to_jsonb(reservation);
END;
$$;

REVOKE ALL ON FUNCTION public.commerce_destination_rates(text,jsonb) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.commerce_destination_rates(text,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public.commerce_physical_checkout(uuid,uuid,uuid,integer,text,uuid,text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.commerce_physical_checkout(uuid,uuid,uuid,integer,text,uuid,text,jsonb) TO service_role;
COMMIT;
