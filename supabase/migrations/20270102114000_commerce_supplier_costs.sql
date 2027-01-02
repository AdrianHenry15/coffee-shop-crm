BEGIN;

CREATE TABLE private.commerce_printify_settlements (
  fulfillment_id uuid PRIMARY KEY,
  organization_id uuid NOT NULL,
  shop_ref text NOT NULL,
  order_ref text NOT NULL,
  cents bigint NOT NULL CHECK(cents BETWEEN 0 AND 99999999),
  verified_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(shop_ref,order_ref),
  FOREIGN KEY(fulfillment_id,organization_id) REFERENCES public.commerce_fulfillments(id,organization_id)
);
ALTER TABLE private.commerce_printify_settlements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.commerce_printify_settlements FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.commerce_record_printify_settlement(
  p_fulfillment_id uuid,p_organization_id uuid,p_shop_ref text,p_order_ref text,p_cents bigint,p_data jsonb
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
  merchant_order uuid;
BEGIN
  IF current_setting('role',true) IS DISTINCT FROM 'service_role' OR auth.uid() IS NOT NULL THEN
    RAISE EXCEPTION 'Supplier reconciliation requires service access' USING ERRCODE='42501';
  END IF;
  SELECT v.id INTO merchant_order
  FROM public.commerce_fulfillments f
  JOIN public.commerce_order_items i ON i.id=f.order_item_id AND i.organization_id=f.organization_id
  JOIN private.verified_commerce_orders v ON v.id=i.order_id AND v.organization_id=f.organization_id
  JOIN private.commerce_physical_orders p ON p.order_id=v.id AND p.organization_id=v.organization_id
  JOIN public.commerce_orders o ON o.id=v.id AND o.organization_id=v.organization_id
  WHERE f.id=p_fulfillment_id AND f.organization_id=p_organization_id
    AND f.fulfillment_type='print_on_demand' AND p.supplier_shop=p_shop_ref
  FOR UPDATE OF o,f;
  IF NOT FOUND THEN RAISE EXCEPTION 'Supplier fulfillment unavailable'; END IF;

  INSERT INTO private.commerce_printify_settlements(fulfillment_id,organization_id,shop_ref,order_ref,cents)
  VALUES(p_fulfillment_id,p_organization_id,p_shop_ref,p_order_ref,p_cents)
  ON CONFLICT(fulfillment_id) DO NOTHING;
  IF NOT EXISTS(SELECT 1 FROM private.commerce_printify_settlements
    WHERE fulfillment_id=p_fulfillment_id AND organization_id=p_organization_id
      AND shop_ref=p_shop_ref AND order_ref=p_order_ref AND cents=p_cents) THEN
    RAISE EXCEPTION 'Supplier cost identity changed';
  END IF;

  IF coalesce(p_data->>'tracking','')<>'' AND NOT EXISTS(
    SELECT 1 FROM public.commerce_shipments WHERE fulfillment_id=p_fulfillment_id AND organization_id=p_organization_id
  ) THEN
    INSERT INTO public.commerce_shipments(organization_id,fulfillment_id,carrier,tracking_number,status,shipped_at)
    VALUES(p_organization_id,p_fulfillment_id,p_data->>'carrier',p_data->>'tracking','shipped',now());
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.commerce_record_printify_settlement(uuid,uuid,text,text,bigint,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.commerce_record_printify_settlement(uuid,uuid,text,text,bigint,jsonb) TO service_role;

COMMIT;
