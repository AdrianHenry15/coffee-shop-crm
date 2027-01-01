BEGIN;
CREATE FUNCTION private.commercial_org(slug_arg text) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE org uuid;
BEGIN
  SELECT id INTO org FROM public.organizations WHERE slug = slug_arg;
  IF org IS NULL OR NOT private.can_manage_catalog(org) THEN
    RAISE EXCEPTION 'Workspace unavailable' USING ERRCODE = '42501';
  END IF;
  PERFORM private.require_crm_capacity_access(org);
  RETURN org;
END;
$$;
REVOKE ALL ON FUNCTION private.commercial_org(text) FROM PUBLIC, anon, authenticated;

CREATE TABLE private.order_customers (
  order_id uuid PRIMARY KEY,
  organization_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  FOREIGN KEY (order_id, organization_id) REFERENCES public.commerce_orders(id, organization_id),
  FOREIGN KEY (customer_id, organization_id) REFERENCES public.customers(id, organization_id)
);
ALTER TABLE private.order_customers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.order_customers FROM PUBLIC, anon, authenticated, service_role;
CREATE TRIGGER available_customer BEFORE INSERT OR UPDATE ON private.order_customers
FOR EACH ROW EXECUTE FUNCTION private.require_available_customer();

CREATE FUNCTION public.commercial_store(p_slug text) RETURNS jsonb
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
    'suppliers', (SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name)), '[]')
      FROM public.commerce_suppliers WHERE organization_id=org AND status<>'archived'),
    'customers', (SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'name',email)), '[]')
      FROM public.customers WHERE organization_id=org AND deleted_at IS NULL),
    'orders', (SELECT coalesce(jsonb_agg(jsonb_build_object('id',o.id,'email',o.customer_email,
      'date',o.created_at,'status',o.status,'total',o.total_cents,'customer',l.customer_id,
      'items',(SELECT jsonb_agg(jsonb_build_object('id',i.id,'sku',i.sku,'quantity',i.quantity,
        'type',i.fulfillment_type,'fulfillment',f.status,'shipping',s.status,'tracking',s.tracking_number))
        FROM public.commerce_order_items i LEFT JOIN public.commerce_fulfillments f
          ON f.order_item_id=i.id AND f.organization_id=org
        LEFT JOIN public.commerce_shipments s ON s.fulfillment_id=f.id AND s.organization_id=org
        WHERE i.order_id=o.id AND i.organization_id=org)) ORDER BY o.created_at DESC), '[]')
      FROM public.commerce_orders o LEFT JOIN private.order_customers l ON l.order_id=o.id
      WHERE o.organization_id=org)
  );
END;
$$;

CREATE FUNCTION public.commercial_edit(p_slug text, p_action text, p_data jsonb) RETURNS void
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
      INSERT INTO public.commerce_suppliers(organization_id,name,provider,external_account_ref)
      VALUES(org,label,'manual',p_data->>'account');
    WHEN 'mapping' THEN
      INSERT INTO public.commerce_supplier_skus(organization_id,variant_id,supplier_id,external_product_ref,external_variant_ref,unit_cost_cents)
      SELECT org,id,(p_data->>'supplier')::uuid,p_data->>'product',p_data->>'variant',(p_data->>'cents')::bigint
      FROM public.commerce_variants WHERE organization_id=org AND id=target AND status='draft' AND fulfillment_type<>'digital';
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
REVOKE ALL ON FUNCTION public.commercial_store(text), public.commercial_edit(text,text,jsonb) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.commercial_store(text), public.commercial_edit(text,text,jsonb) TO authenticated;
COMMIT;
