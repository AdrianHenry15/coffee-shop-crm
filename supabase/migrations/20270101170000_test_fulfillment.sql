BEGIN;
-- Simulations are isolated from the real order, payment and fulfillment state machines.
CREATE TABLE private.checkout_previews (
  id uuid PRIMARY KEY,
  org uuid NOT NULL REFERENCES public.organizations(id),
  variant uuid NOT NULL,
  sku text NOT NULL,
  quantity integer NOT NULL CHECK(quantity BETWEEN 1 AND 100),
  cents bigint NOT NULL CHECK(cents BETWEEN 50 AND 99999999),
  state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','shipped','delivered')),
  carrier text CHECK(length(carrier) BETWEEN 1 AND 100),
  tracking text CHECK(length(tracking) BETWEEN 1 AND 255),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY(variant,org) REFERENCES public.commerce_variants(id,organization_id)
);
ALTER TABLE private.checkout_previews ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.checkout_previews FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.commercial_shipping(p_slug text,p_item uuid,p_state text,p_carrier text,p_tracking text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE merchant uuid := private.commercial_org(p_slug);
BEGIN
  IF p_state='pending' THEN
    INSERT INTO private.checkout_previews(id,org,variant,sku,quantity,cents)
    SELECT p_item,merchant,v.id,v.sku,p_tracking::int,v.price_cents
    FROM public.commerce_variants v
    JOIN public.commerce_products p ON p.id=v.product_id AND p.organization_id=merchant AND p.status='active'
    JOIN public.commerce_storefronts s ON s.id=p.storefront_id AND s.organization_id=merchant AND s.status='active'
    JOIN public.catalog_items c ON c.id=p.catalog_item_id AND c.organization_id=merchant AND c.status='published'
    WHERE v.id=p_carrier::uuid AND v.organization_id=merchant AND v.status='active' AND v.availability='available'
      AND v.fulfillment_type IN ('manual','print_on_demand') AND v.attributes->>'supplierAvailable' IS DISTINCT FROM 'false'
    ON CONFLICT(id) DO NOTHING;
  ELSIF p_state='shipped' THEN
    UPDATE private.checkout_previews SET state=p_state,carrier=btrim(p_carrier),tracking=btrim(p_tracking)
    WHERE org=merchant AND id=p_item AND state='pending' AND p_carrier IS NOT NULL AND p_tracking IS NOT NULL;
  ELSIF p_state='delivered' THEN
    UPDATE private.checkout_previews SET state=p_state WHERE org=merchant AND id=p_item AND state='shipped';
  ELSE RAISE EXCEPTION 'Invalid shipment status';
  END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'Preview unavailable'; END IF;
END;
$$;

CREATE FUNCTION public.commercial_previews(p_slug text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE merchant uuid := private.commercial_org(p_slug);
BEGIN
  RETURN jsonb_build_object(
    'variants',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'name',sku)),'[]') FROM public.commerce_variants
      WHERE organization_id=merchant AND status='active' AND availability='available' AND fulfillment_type<>'digital'),
    'previews',(SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY created_at DESC),'[]') FROM private.checkout_previews p WHERE org=merchant));
END;
$$;
REVOKE ALL ON FUNCTION public.commercial_shipping(text,uuid,text,text,text),public.commercial_previews(text) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.commercial_shipping(text,uuid,text,text,text),public.commercial_previews(text) TO authenticated;
COMMIT;
