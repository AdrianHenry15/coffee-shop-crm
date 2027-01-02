BEGIN;

ALTER TABLE private.commerce_website_scopes ADD COLUMN read_enabled boolean NOT NULL DEFAULT true;

-- Payment ownership and return URLs are approved outside the merchant UI.
CREATE TABLE private.commerce_website_checkout_approvals (
  connection_id uuid PRIMARY KEY REFERENCES private.commerce_website_scopes(connection_id) ON DELETE CASCADE,
  organization_id uuid NOT NULL,
  storefront_id uuid NOT NULL,
  brand text NOT NULL CHECK(length(btrim(brand)) BETWEEN 1 AND 200),
  provider_account_ref text NOT NULL CHECK(provider_account_ref ~ '^acct_[A-Za-z0-9]+$'),
  success_url text NOT NULL CHECK(length(success_url) BETWEEN 1 AND 1000),
  cancel_url text NOT NULL CHECK(length(cancel_url) BETWEEN 1 AND 1000),
  FOREIGN KEY (storefront_id,organization_id) REFERENCES public.commerce_storefronts(id,organization_id) ON DELETE CASCADE
);
ALTER TABLE private.commerce_website_checkout_approvals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.commerce_website_checkout_approvals FROM PUBLIC,anon,authenticated,service_role;

INSERT INTO private.commerce_website_checkout_approvals
SELECT DISTINCT connection_id,organization_id,storefront_id,brand,provider_account_ref,success_url,cancel_url
FROM private.commerce_website_checkout_keys k
WHERE revoked_at IS NULL AND NOT EXISTS (
  SELECT 1 FROM private.commerce_website_checkout_keys other WHERE other.connection_id=k.connection_id AND other.revoked_at IS NULL
    AND (other.organization_id,other.storefront_id,other.brand,other.provider_account_ref,other.success_url,other.cancel_url)
    IS DISTINCT FROM (k.organization_id,k.storefront_id,k.brand,k.provider_account_ref,k.success_url,k.cancel_url)
);

CREATE FUNCTION private.retire_website_checkout_on_approval_change()
RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
  IF TG_OP='DELETE' OR NEW IS DISTINCT FROM OLD THEN
    UPDATE private.commerce_website_checkout_keys SET revoked_at=now()
    WHERE connection_id=OLD.connection_id AND organization_id=OLD.organization_id AND revoked_at IS NULL;
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION private.retire_website_checkout_on_approval_change() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER retire_website_checkout_on_approval_change AFTER UPDATE OR DELETE
ON private.commerce_website_checkout_approvals FOR EACH ROW
EXECUTE FUNCTION private.retire_website_checkout_on_approval_change();

CREATE FUNCTION public.commerce_manage_website_connection(p_slug text,p_action text,p_data jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
  merchant uuid := private.commercial_org(p_slug);
  connection uuid := (p_data->>'connection')::uuid;
  storefront uuid := (p_data->>'storefront')::uuid;
  brand_name text := btrim(p_data->>'brand');
  scope private.commerce_website_scopes;
  approval private.commerce_website_checkout_approvals;
  credential text;
  credential_hash text;
BEGIN
  IF p_action='read' THEN
    RETURN jsonb_build_object(
      'stores',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name,'status',status) ORDER BY name),'[]')
        FROM public.commerce_storefronts WHERE organization_id=merchant AND status<>'archived'),
      'connections',(SELECT coalesce(jsonb_agg(jsonb_build_object(
          'id',c.id,'name',c.name,'enabled',c.enabled,'storefront',w.storefront_id,
          'activeStorefront',s.status='active','brand',w.brand,'readEnabled',w.read_enabled,
          'providerAccount',a.provider_account_ref,
          'checkoutIssued',EXISTS(SELECT 1 FROM private.commerce_website_checkout_keys k
            WHERE k.connection_id=c.id AND k.revoked_at IS NULL
              AND (k.organization_id,k.storefront_id,k.brand,k.provider_account_ref,k.success_url,k.cancel_url)
                =(a.organization_id,a.storefront_id,a.brand,a.provider_account_ref,a.success_url,a.cancel_url)),
          'destinations',(SELECT count(*) FROM private.commerce_destination_rates r
            WHERE r.organization_id=merchant AND r.storefront_id=w.storefront_id)
        ) ORDER BY c.name),'[]')
        FROM public.catalog_website_connections c
        LEFT JOIN private.commerce_website_scopes w ON w.connection_id=c.id AND w.organization_id=merchant
        LEFT JOIN public.commerce_storefronts s ON s.id=w.storefront_id AND s.organization_id=merchant
        LEFT JOIN private.commerce_website_checkout_approvals a ON a.connection_id=c.id AND a.organization_id=merchant
          AND a.storefront_id=w.storefront_id AND a.brand=w.brand
        WHERE c.organization_id=merchant)
    );
  END IF;

  PERFORM 1 FROM public.catalog_website_connections WHERE id=connection AND organization_id=merchant FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Website connection unavailable' USING ERRCODE='42501'; END IF;

  SELECT * INTO scope FROM private.commerce_website_scopes WHERE connection_id=connection AND organization_id=merchant FOR UPDATE;
  IF p_action IN ('configure','read-rotate') THEN
    IF p_action='configure' THEN
      IF brand_name IS NULL OR length(brand_name) NOT BETWEEN 1 AND 200 THEN RAISE EXCEPTION 'Enter a product brand'; END IF;
      IF NOT EXISTS(SELECT 1 FROM public.commerce_storefronts
        WHERE id=storefront AND organization_id=merchant AND status<>'archived') THEN RAISE EXCEPTION 'Storefront unavailable'; END IF;
    ELSIF scope.connection_id IS NOT NULL THEN
      storefront := scope.storefront_id;
      brand_name := scope.brand;
    ELSE
      RAISE EXCEPTION 'Choose a storefront and brand first';
    END IF;
    IF p_action='configure' AND scope.connection_id IS NOT NULL
      AND (scope.storefront_id,scope.brand) IS DISTINCT FROM (storefront,brand_name) THEN
      UPDATE private.commerce_website_checkout_keys SET revoked_at=now() WHERE connection_id=connection AND revoked_at IS NULL;
      DELETE FROM private.commerce_website_checkout_approvals WHERE connection_id=connection AND organization_id=merchant;
    END IF;
    credential := 'commerce_read_'||encode(extensions.gen_random_bytes(32),'hex');
    credential_hash := encode(sha256(convert_to(credential,'UTF8')),'hex');
    INSERT INTO private.commerce_website_scopes(connection_id,organization_id,storefront_id,brand,key_hash)
    VALUES(connection,merchant,storefront,brand_name,credential_hash)
    ON CONFLICT(connection_id) DO UPDATE
      SET storefront_id=excluded.storefront_id,brand=excluded.brand,key_hash=excluded.key_hash,read_enabled=true
      WHERE commerce_website_scopes.organization_id=merchant;
    IF NOT FOUND THEN RAISE EXCEPTION 'Website scope unavailable' USING ERRCODE='42501'; END IF;
  ELSIF scope.connection_id IS NULL THEN
    RAISE EXCEPTION 'Choose a storefront and brand first';
  ELSIF p_action='read-revoke' THEN
    UPDATE private.commerce_website_scopes SET read_enabled=false,
      key_hash=encode(extensions.gen_random_bytes(32),'hex') WHERE connection_id=connection AND organization_id=merchant;
  ELSIF p_action IN ('checkout-rotate','checkout-revoke') THEN
    IF p_action='checkout-rotate' THEN
      SELECT * INTO approval FROM private.commerce_website_checkout_approvals a WHERE a.connection_id=connection
        AND a.organization_id=merchant AND a.storefront_id=scope.storefront_id AND a.brand=scope.brand FOR SHARE;
      IF NOT FOUND THEN RAISE EXCEPTION 'An operator must approve the Stripe test account and return URLs first'; END IF;
    END IF;
    UPDATE private.commerce_website_checkout_keys SET revoked_at=now()
    WHERE connection_id=connection AND organization_id=merchant AND revoked_at IS NULL;
    IF p_action='checkout-rotate' THEN
      credential := 'commerce_test_'||encode(extensions.gen_random_bytes(32),'hex');
      credential_hash := encode(sha256(convert_to(credential,'UTF8')),'hex');
      INSERT INTO private.commerce_website_checkout_keys(key_hash,connection_id,organization_id,storefront_id,brand,
        provider_account_ref,success_url,cancel_url)
      VALUES(credential_hash,connection,merchant,scope.storefront_id,scope.brand,approval.provider_account_ref,
        approval.success_url,approval.cancel_url);
    END IF;
  ELSE
    RAISE EXCEPTION 'Unsupported connection action';
  END IF;
  RETURN jsonb_strip_nulls(jsonb_build_object('credential',credential));
END;
$$;

REVOKE ALL ON FUNCTION public.commerce_manage_website_connection(text,text,jsonb) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.commerce_manage_website_connection(text,text,jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.commerce_resolve_website_checkout(p_key_hash text,p_variant_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT jsonb_build_object(
    'organizationId',w.organization_id,'storefrontId',w.storefront_id,
    'providerAccountRef',k.provider_account_ref,'successUrl',k.success_url,'cancelUrl',k.cancel_url
  )
  FROM private.commerce_website_checkout_keys k
  JOIN private.commerce_website_scopes w ON w.connection_id=k.connection_id AND w.organization_id=k.organization_id
    AND w.storefront_id=k.storefront_id AND w.brand=k.brand
  JOIN private.commerce_website_checkout_approvals a ON a.connection_id=k.connection_id
    AND (k.organization_id,k.storefront_id,k.brand,k.provider_account_ref,k.success_url,k.cancel_url)
      =(a.organization_id,a.storefront_id,a.brand,a.provider_account_ref,a.success_url,a.cancel_url)
  JOIN public.catalog_website_connections c ON c.id=w.connection_id AND c.organization_id=w.organization_id AND c.enabled
  JOIN public.commerce_storefronts s ON s.id=w.storefront_id AND s.organization_id=w.organization_id AND s.status='active'
  JOIN public.commerce_variants v ON v.id=p_variant_id AND v.organization_id=w.organization_id AND v.attributes->>'brand'=w.brand
  JOIN public.commerce_products p ON p.id=v.product_id AND p.organization_id=w.organization_id AND p.storefront_id=w.storefront_id
  WHERE k.key_hash=p_key_hash AND k.revoked_at IS NULL;
$$;
CREATE OR REPLACE FUNCTION public.commerce_read_products(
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
  WHERE w.key_hash = p_key_hash AND w.read_enabled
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
        'id',v.id,'name', v.name, 'priceCents', v.price_cents,'fulfillmentType',v.fulfillment_type,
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

CREATE OR REPLACE FUNCTION public.commerce_read_perks(p_key_hash text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE scope record;
  access record;
BEGIN
  SELECT w.organization_id,c.api_key_hash,o.slug INTO scope
  FROM private.commerce_website_scopes w
  JOIN public.catalog_website_connections c ON c.id=w.connection_id AND c.organization_id=w.organization_id AND c.enabled
  JOIN public.commerce_storefronts s ON s.id=w.storefront_id AND s.organization_id=w.organization_id AND s.status='active'
  JOIN public.organizations o ON o.id=w.organization_id
  WHERE w.key_hash=p_key_hash AND w.read_enabled FOR SHARE OF w,c,s;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT * INTO access FROM public.consume_catalog_website_request(scope.api_key_hash);
  IF NOT FOUND OR access.organization_id IS DISTINCT FROM scope.organization_id THEN RETURN NULL; END IF;
  IF NOT access.allowed THEN RETURN jsonb_build_object('retryAfter',access.retry_after); END IF;
  PERFORM private.require_crm_capacity_access(scope.organization_id);
  RETURN jsonb_build_object('merchant',scope.slug,'offers',(
    SELECT coalesce(jsonb_agg(jsonb_build_object('title',a.title,'points',a.cost,'until',a.ends,
      'purchaseRequired',a.purchase_required) ORDER BY a.ends,a.id),'[]')
    FROM private.reward_offers a WHERE a.org=scope.organization_id AND current_date BETWEEN a.starts AND a.ends
      AND (SELECT count(*) FROM private.reward_ledger WHERE offer=a.id)<a.capacity));
END;
$$;
CREATE OR REPLACE FUNCTION public.commerce_destination_rates(p_slug text,p_data jsonb)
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
      IF region_code IS NULL OR region_code NOT IN (
        'AL', 'AK', 'AZ', 'AR', 'CA', 'CO', 'CT', 'DE', 'DC', 'FL', 'GA', 'HI', 'ID', 'IL', 'IN', 'IA', 'KS', 'KY', 'LA', 'ME', 'MD', 'MA', 'MI', 'MN', 'MS', 'MO', 'MT', 'NE', 'NV', 'NH', 'NJ', 'NM', 'NY', 'NC', 'ND', 'OH', 'OK', 'OR', 'PA', 'RI', 'SC', 'SD', 'TN', 'TX', 'UT', 'VT', 'VA', 'WA', 'WV', 'WI', 'WY', 'AS', 'GU', 'MP', 'PR', 'VI'
      ) THEN RAISE EXCEPTION 'Choose a supported US destination'; END IF;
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

COMMIT;
