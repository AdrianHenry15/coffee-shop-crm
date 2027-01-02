BEGIN;

-- Existing order guards, item allocation checks and tenant foreign keys still apply.
ALTER TABLE public.commerce_shipments DROP CONSTRAINT commerce_shipments_foundation_state_check;
ALTER TABLE public.commerce_shipments ADD CONSTRAINT commerce_shipments_tracking_state_check CHECK (
  (status='pending' AND shipped_at IS NULL AND delivered_at IS NULL AND tracking_number IS NULL)
  OR (status IN ('shipped','delivered') AND shipped_at IS NOT NULL
    AND (status='delivered')=(delivered_at IS NOT NULL)
    AND length(btrim(carrier))>0 AND length(btrim(tracking_number))>0
    AND carrier IS NOT NULL AND tracking_number IS NOT NULL)
);

CREATE FUNCTION private.prepare_physical_fulfillment()
RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
  INSERT INTO public.commerce_fulfillments(organization_id,order_item_id,supplier_id,fulfillment_type,quantity)
  SELECT NEW.organization_id,i.id,po.supplier_id,i.fulfillment_type,i.quantity
  FROM private.commerce_physical_orders po JOIN public.commerce_order_items i
    ON i.order_id=po.order_id AND i.organization_id=po.organization_id
  WHERE po.order_id=NEW.id AND po.organization_id=NEW.organization_id;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.prepare_physical_fulfillment() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER prepare_physical_fulfillment AFTER UPDATE OF status ON public.commerce_orders
FOR EACH ROW WHEN (OLD.status='draft' AND NEW.status='confirmed')
EXECUTE FUNCTION private.prepare_physical_fulfillment();

CREATE FUNCTION public.commerce_fulfillment_action(p_slug text,p_id uuid,p_action text,p_data jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
  merchant uuid := private.commercial_org(p_slug);
  fulfillment record;
  destination jsonb;
BEGIN
  SELECT f.id,f.status,f.fulfillment_type,f.quantity,po.address,po.supplier_shop,po.supplier_product,
    po.supplier_variant,po.unit_cost_cents,o.id AS order_id,o.customer_email
    INTO fulfillment
  FROM public.commerce_fulfillments f
  JOIN public.commerce_order_items i ON i.id=f.order_item_id AND i.organization_id=f.organization_id
  JOIN private.commerce_physical_orders po ON po.order_id=i.order_id AND po.organization_id=f.organization_id
  JOIN private.verified_commerce_orders v ON v.id=i.order_id AND v.organization_id=f.organization_id
  JOIN public.commerce_orders o ON o.id=v.id AND o.organization_id=v.organization_id
  WHERE f.organization_id=merchant AND f.id=p_id AND (f.status='pending' OR p_action='printify-sync')
  FOR UPDATE OF o,f;
  IF NOT FOUND THEN RAISE EXCEPTION 'Fulfillment unavailable'; END IF;

  IF p_action IN ('printify','printify-sync') AND fulfillment.fulfillment_type='print_on_demand' THEN
    IF p_action='printify' AND EXISTS(SELECT 1 FROM public.commerce_shipments
       WHERE fulfillment_id=p_id AND organization_id=merchant) THEN RAISE EXCEPTION 'Order already shipped'; END IF;
    destination := fulfillment.address;
    RETURN jsonb_build_object('organizationId',merchant,'shopId',fulfillment.supplier_shop,'estimatedItemCostCents',
      fulfillment.unit_cost_cents*fulfillment.quantity,'order',jsonb_build_object(
        'external_id',fulfillment.id,'label',fulfillment.order_id,
        'line_items',jsonb_build_array(jsonb_build_object('product_id',fulfillment.supplier_product,
          'variant_id',fulfillment.supplier_variant,'quantity',fulfillment.quantity)),
        'address_to',jsonb_build_object('first_name',split_part(destination->>'name',' ',1),
          'last_name',btrim(substr(destination->>'name',length(split_part(destination->>'name',' ',1))+1)),
          'email',fulfillment.customer_email,'country','US','region',destination->>'region',
          'address1',destination->>'line1','address2',destination->>'line2',
          'city',destination->>'city','zip',destination->>'postalCode')));
  ELSIF p_action='shipped' THEN
    IF EXISTS(SELECT 1 FROM public.commerce_shipments WHERE fulfillment_id=p_id AND organization_id=merchant) THEN
      RAISE EXCEPTION 'Shipment already recorded';
    END IF;
    INSERT INTO public.commerce_shipments(organization_id,fulfillment_id,carrier,tracking_number,status,shipped_at)
    VALUES(merchant,p_id,btrim(p_data->>'carrier'),btrim(p_data->>'tracking'),'shipped',now());
  ELSIF p_action='delivered' THEN
    UPDATE public.commerce_shipments SET status='delivered',delivered_at=now()
    WHERE organization_id=merchant AND fulfillment_id=p_id AND status='shipped';
    IF NOT FOUND THEN RAISE EXCEPTION 'Record shipment before delivery'; END IF;
  ELSE RAISE EXCEPTION 'Unsupported fulfillment operation';
  END IF;
  RETURN jsonb_build_object('status',p_action);
END;
$$;
REVOKE ALL ON FUNCTION public.commerce_fulfillment_action(text,uuid,text,jsonb) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.commerce_fulfillment_action(text,uuid,text,jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.commercial_store(p_slug text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE org uuid := private.commercial_org(p_slug);
BEGIN
  RETURN jsonb_build_object(
    'stores', (SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name,'status',status)), '[]')
      FROM public.commerce_storefronts WHERE organization_id=org),
    'catalog', (SELECT coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name)), '[]')
      FROM public.catalog_items c JOIN public.catalog_template_versions v ON v.id=c.template_version_id
      JOIN public.catalog_templates t ON t.id=v.template_id WHERE c.organization_id=org AND c.status='published'
      AND t.kind='product' AND t.archived_at IS NULL),
    'suppliers', (SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name,'provider',provider)), '[]')
      FROM public.commerce_suppliers WHERE organization_id=org AND status<>'archived'),
    'mappingVariants',(SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id',v.id,'name',c.name||' / '||v.name,'status',v.status,'type',v.fulfillment_type)
        ORDER BY c.name,v.name),'[]')
      FROM public.commerce_variants v
      JOIN public.commerce_products p ON p.id=v.product_id AND p.organization_id=v.organization_id
      JOIN public.catalog_items c ON c.id=p.catalog_item_id AND c.organization_id=v.organization_id
      WHERE v.organization_id=org AND v.status IN ('draft','active') AND v.fulfillment_type<>'digital'),
    'customers', (SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'name',email)), '[]')
      FROM public.customers WHERE organization_id=org AND deleted_at IS NULL),
    'orders', (SELECT coalesce(jsonb_agg(jsonb_build_object('id',o.id,'email',o.customer_email,
      'date',o.created_at,'status',CASE WHEN r.cents=o.total_cents THEN 'refunded'
        WHEN r.cents>0 THEN 'partially_refunded' ELSE o.status END,'refunded',coalesce(r.cents,0),'total',o.total_cents,'customer',l.customer_id,
      'subtotal',o.subtotal_cents,'tax',o.tax_cents,'shipping',o.shipping_cents,
      'address',(SELECT po.address FROM private.commerce_physical_orders po WHERE po.order_id=o.id AND po.organization_id=org),
      'items',(SELECT jsonb_agg(jsonb_build_object('id',i.id,'sku',i.sku,'quantity',i.quantity,
        'type',i.fulfillment_type,'fulfillment',f.status,'fulfillmentId',f.id,'supplierShop',po.supplier_shop,
        'shipping',s.status,'tracking',s.tracking_number,'carrier',s.carrier))
        FROM public.commerce_order_items i LEFT JOIN public.commerce_fulfillments f
          ON f.order_item_id=i.id AND f.organization_id=org
        LEFT JOIN public.commerce_shipments s ON s.fulfillment_id=f.id AND s.organization_id=org
        LEFT JOIN private.commerce_physical_orders po ON po.order_id=i.order_id AND po.organization_id=org
        WHERE i.order_id=o.id AND i.organization_id=org)) ORDER BY o.created_at DESC), '[]')
      FROM public.commerce_orders o LEFT JOIN private.order_customers l ON l.order_id=o.id
      LEFT JOIN private.commerce_refund_totals r ON r.order_id=o.id AND r.organization_id=o.organization_id
      WHERE o.organization_id=org)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.commercial_edit(p_slug text, p_action text, p_data jsonb) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  org uuid := private.commercial_org(p_slug);
  target uuid := (p_data->>'id')::uuid;
  label text := btrim(p_data->>'name');
BEGIN
  PERFORM 1 FROM public.organizations WHERE id=org FOR UPDATE;
  CASE p_action
    WHEN 'store' THEN
      INSERT INTO public.commerce_storefronts(organization_id,name,slug)
      VALUES(org,label,p_data->>'slug');
    WHEN 'activate' THEN
      UPDATE public.commerce_storefronts SET status='active' WHERE organization_id=org AND id=target AND status='draft';
    WHEN 'product' THEN
      INSERT INTO public.commerce_products(organization_id,storefront_id,catalog_item_id)
      SELECT org,target,c.id FROM public.catalog_items c
      JOIN public.catalog_template_versions tv ON tv.id=c.template_version_id AND tv.organization_id=org
      JOIN public.catalog_templates t ON t.id=tv.template_id AND t.organization_id=org
      WHERE c.organization_id=org AND c.id=(p_data->>'catalog')::uuid AND c.status='published'
        AND t.kind='product' AND t.archived_at IS NULL;
    WHEN 'variant' THEN
      INSERT INTO public.commerce_variants(organization_id,product_id,name,sku,fulfillment_type,price_cents,attributes)
      SELECT org,id,label,btrim(p_data->>'sku'),p_data->>'type',(p_data->>'cents')::bigint,
        jsonb_build_object('brand',btrim(p_data->>'brand'))
      FROM public.commerce_products WHERE organization_id=org AND id=target AND status='draft'
        AND (p_data->>'cents')::bigint BETWEEN 50 AND 99999999 AND length(btrim(p_data->>'brand')) BETWEEN 1 AND 200;
    WHEN 'supplier' THEN
      INSERT INTO public.commerce_suppliers(organization_id,name,provider,external_account_ref,status)
      VALUES(org,label,CASE WHEN p_data->>'provider'='printify' THEN 'printify' ELSE 'manual' END,
        p_data->>'account',CASE WHEN p_data->>'provider'='printify' THEN 'active' ELSE 'inactive' END);
      IF p_data->>'provider'='printify' AND coalesce(p_data->>'account','') !~ '^[0-9]{1,18}$' THEN
        RAISE EXCEPTION 'Numeric Printify shop ID required';
      END IF;
    WHEN 'mapping' THEN
      IF EXISTS(SELECT 1 FROM public.commerce_suppliers WHERE organization_id=org
        AND id=(p_data->>'supplier')::uuid AND provider='printify') THEN
        IF coalesce(p_data->>'variant','') !~ '^[0-9]{1,9}$' OR coalesce(p_data->>'product','') !~ '^[a-zA-Z0-9_-]{1,100}$' THEN
          RAISE EXCEPTION 'Invalid Printify mapping';
        END IF;
        IF EXISTS(SELECT 1 FROM public.commerce_supplier_skus m
          JOIN public.commerce_suppliers s ON s.id=m.supplier_id AND s.organization_id=m.organization_id
          WHERE m.organization_id=org AND m.variant_id=target AND m.status='active' AND s.provider='printify'
            AND s.id<>(p_data->>'supplier')::uuid) THEN
          RAISE EXCEPTION 'Variant already has an active Printify mapping';
        END IF;
      END IF;
      INSERT INTO public.commerce_supplier_skus(organization_id,variant_id,supplier_id,external_product_ref,external_variant_ref,unit_cost_cents,status)
      SELECT org,v.id,s.id,p_data->>'product',p_data->>'variant',(p_data->>'cents')::bigint,
        CASE WHEN s.provider='printify' THEN 'active' ELSE 'inactive' END
      FROM public.commerce_variants v JOIN public.commerce_suppliers s ON s.organization_id=v.organization_id
      WHERE v.organization_id=org AND v.id=target
        AND ((s.provider='printify' AND v.status IN ('active','draft') AND v.fulfillment_type='print_on_demand')
          OR (s.provider<>'printify' AND v.status='draft' AND v.fulfillment_type<>'digital'))
        AND s.id=(p_data->>'supplier')::uuid AND s.status<>'archived'
      ON CONFLICT(supplier_id,variant_id) DO UPDATE SET
        external_product_ref=excluded.external_product_ref,external_variant_ref=excluded.external_variant_ref,
        unit_cost_cents=excluded.unit_cost_cents,status=excluded.status;
    WHEN 'publish' THEN
      UPDATE public.commerce_products p SET status='active'
      FROM public.catalog_items c, public.commerce_storefronts s, public.catalog_template_versions tv, public.catalog_templates t
      WHERE p.organization_id=org AND p.id=target AND p.status='draft'
        AND s.id=p.storefront_id AND s.organization_id=org AND s.status='active'
        AND c.id=p.catalog_item_id AND c.organization_id=org AND c.status='published'
        AND tv.id=c.template_version_id AND tv.organization_id=org AND t.id=tv.template_id AND t.organization_id=org
        AND t.kind='product' AND t.archived_at IS NULL
        AND EXISTS (SELECT 1 FROM public.commerce_variants v WHERE v.product_id=p.id AND v.organization_id=org AND v.status='draft')
        AND NOT EXISTS (SELECT 1 FROM public.commerce_variants v WHERE v.product_id=p.id AND v.organization_id=org
          AND v.status='draft' AND (v.price_cents NOT BETWEEN 50 AND 99999999
            OR v.attributes->>'supplierAvailable'='false'
            OR (v.fulfillment_type='digital' AND NOT EXISTS (
              SELECT 1 FROM public.commerce_variant_assets a JOIN public.commerce_digital_assets d
                ON d.id=a.asset_id AND d.organization_id=org AND d.status='ready'
              WHERE a.variant_id=v.id AND a.organization_id=org))
            OR (v.fulfillment_type='print_on_demand' AND NOT EXISTS (
              SELECT 1 FROM public.commerce_supplier_skus m WHERE m.variant_id=v.id AND m.organization_id=org AND m.status<>'archived'))));
      IF NOT FOUND THEN RAISE EXCEPTION 'Product unavailable'; END IF;
      UPDATE public.commerce_variants SET status='active', availability='available'
      WHERE organization_id=org AND product_id=target AND status='draft';
    WHEN 'link' THEN
      INSERT INTO private.order_customers(order_id,organization_id,customer_id)
      VALUES(target,org,(p_data->>'customer')::uuid)
      ON CONFLICT(order_id) DO UPDATE SET customer_id=excluded.customer_id
      WHERE order_customers.organization_id=org;
    WHEN 'unlink' THEN
      DELETE FROM private.order_customers WHERE order_id=target AND organization_id=org;
    ELSE RAISE EXCEPTION 'Invalid operation';
  END CASE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Unable to apply change'; END IF;
END;
$$;
COMMIT;
