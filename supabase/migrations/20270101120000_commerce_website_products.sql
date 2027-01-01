BEGIN;

-- Dedicated read keys cannot authorize the organization-wide Catalog API.
CREATE TABLE private.commerce_website_scopes (
  connection_id uuid PRIMARY KEY REFERENCES public.catalog_website_connections(id) ON DELETE CASCADE,
  organization_id uuid NOT NULL,
  storefront_id uuid NOT NULL,
  brand text NOT NULL CHECK (length(btrim(brand)) BETWEEN 1 AND 200),
  key_hash text NOT NULL UNIQUE CHECK (key_hash ~ '^[0-9a-f]{64}$'),
  FOREIGN KEY (storefront_id, organization_id)
    REFERENCES public.commerce_storefronts(id, organization_id) ON DELETE CASCADE
);
ALTER TABLE private.commerce_website_scopes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.commerce_website_scopes FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.commerce_read_products(
  p_key_hash text, p_slug text, p_offset integer
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  scope record;
  access record;
  result jsonb;
BEGIN
  IF p_offset IS NULL OR p_offset NOT BETWEEN 0 AND 19980 THEN
    RAISE EXCEPTION 'Invalid offset' USING ERRCODE = '22023';
  END IF;

  SELECT w.*, c.api_key_hash, s.name AS store_name, s.slug AS store_slug, s.currency
    INTO scope
  FROM private.commerce_website_scopes w
  JOIN public.catalog_website_connections c
    ON c.id = w.connection_id AND c.organization_id = w.organization_id AND c.enabled
  JOIN public.commerce_storefronts s
    ON s.id = w.storefront_id AND s.organization_id = w.organization_id AND s.status = 'active'
  WHERE w.key_hash = p_key_hash
  FOR SHARE OF w, c, s;
  IF NOT FOUND THEN RETURN NULL; END IF;

  SELECT * INTO access FROM public.consume_catalog_website_request(scope.api_key_hash);
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF NOT access.allowed THEN
    RETURN jsonb_build_object('retryAfter', access.retry_after);
  END IF;
  IF access.organization_id IS DISTINCT FROM scope.organization_id THEN RETURN NULL; END IF;

  SELECT jsonb_build_object(
    'storefront', jsonb_build_object('name', scope.store_name, 'slug', scope.store_slug,
                                     'brand', scope.brand, 'currency', scope.currency),
    'products', coalesce(jsonb_agg(row.product ORDER BY row.slug), '[]'::jsonb)
  ) INTO result
  FROM (
    SELECT c.slug, jsonb_build_object(
      'slug', c.slug, 'name', c.name, 'summary', c.summary, 'variants', variants.items,
      'image', (SELECT i.object_path FROM public.catalog_item_images i
                WHERE i.organization_id = c.organization_id AND i.item_id = c.id
                  AND i.working_draft_id IS NULL AND i.object_path IS NOT NULL
                ORDER BY i.position, i.created_at, i.id LIMIT 1)
    ) AS product
    FROM public.commerce_products p
    JOIN public.catalog_items c ON c.id = p.catalog_item_id AND c.organization_id = p.organization_id
    JOIN public.catalog_template_versions tv ON tv.id = c.template_version_id AND tv.organization_id = c.organization_id
    JOIN public.catalog_templates t ON t.id = tv.template_id AND t.organization_id = c.organization_id
    JOIN LATERAL (
      SELECT jsonb_agg(jsonb_build_object(
        'name', v.name, 'priceCents', v.price_cents,
        'mockup', v.attributes->'mockupUrls'->>0
      ) ORDER BY v.price_cents, v.name, v.id) AS items
      FROM public.commerce_variants v
      WHERE v.organization_id = p.organization_id AND v.product_id = p.id
        AND v.status = 'active' AND v.availability = 'available' AND v.currency = scope.currency
        AND v.attributes->>'brand' = scope.brand
        AND v.attributes->>'supplierAvailable' IS DISTINCT FROM 'false'
    ) variants ON variants.items IS NOT NULL
    WHERE p.organization_id = scope.organization_id AND p.storefront_id = scope.storefront_id
      AND p.status = 'active' AND c.status = 'published' AND t.kind = 'product' AND t.archived_at IS NULL
      AND (p_slug IS NULL OR c.slug = p_slug)
      AND NOT EXISTS (
        SELECT 1 FROM public.commerce_variants other
        WHERE other.organization_id = p.organization_id AND other.product_id = p.id
          AND other.status = 'active' AND other.attributes->>'brand' IS DISTINCT FROM scope.brand
      )
    ORDER BY c.slug OFFSET p_offset LIMIT 21
  ) row;
  RETURN result;
END;
$$;

REVOKE ALL ON FUNCTION public.commerce_read_products(text,text,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.commerce_read_products(text,text,integer) TO service_role;
COMMIT;
