BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap
WITH SCHEMA extensions;

SET LOCAL search_path = public, extensions;

SELECT no_plan();

-- Synthetic organizations and users.
DO $$
DECLARE
    v_org_a uuid := gen_random_uuid();
    v_org_b uuid := gen_random_uuid();
    v_owner uuid := gen_random_uuid();
    v_member uuid := gen_random_uuid();
    v_outsider uuid := gen_random_uuid();
    v_store_a uuid := gen_random_uuid();
    v_store_b uuid := gen_random_uuid();
    v_template uuid := gen_random_uuid();
    v_version uuid := gen_random_uuid();
    v_item uuid := gen_random_uuid();
    v_product uuid := gen_random_uuid();
    v_variant uuid := gen_random_uuid();
BEGIN
    PERFORM set_config('test.commerce_org_a', v_org_a::text, true);
    PERFORM set_config('test.commerce_org_b', v_org_b::text, true);
    PERFORM set_config('test.commerce_owner', v_owner::text, true);
    PERFORM set_config('test.commerce_member', v_member::text, true);
    PERFORM set_config('test.commerce_outsider', v_outsider::text, true);
    PERFORM set_config('test.commerce_store_a', v_store_a::text, true);
    PERFORM set_config('test.commerce_store_b', v_store_b::text, true);
    PERFORM set_config('test.commerce_item', v_item::text, true);
    PERFORM set_config('test.commerce_product', v_product::text, true);
    PERFORM set_config('test.commerce_variant', v_variant::text, true);

    INSERT INTO auth.users (
        id, email, email_confirmed_at, raw_user_meta_data
    )
    SELECT
        actor.id,
        actor.id::text || '@example.test',
        now(),
        '{"first_name":"Commerce","last_name":"Test"}'::jsonb
    FROM (
        VALUES (v_owner), (v_member), (v_outsider)
    ) AS actor(id);

    INSERT INTO public.organizations (id, name, slug)
    VALUES
        (v_org_a, 'Commerce Test A', 'commerce-a-' || v_org_a),
        (v_org_b, 'Commerce Test B', 'commerce-b-' || v_org_b);

    UPDATE public.organization_subscriptions
    SET plan_id = 'pro', status = 'active'
    WHERE organization_id IN (v_org_a, v_org_b);

    INSERT INTO public.organization_members (
        organization_id, user_id, role, status
    )
    VALUES
        (v_org_a, v_owner, 'owner', 'active'),
        (v_org_a, v_member, 'member', 'active'),
        (v_org_b, v_outsider, 'owner', 'active');

    INSERT INTO public.catalog_templates (
        id, organization_id, name, kind
    )
    VALUES (
        v_template, v_org_a, 'Digital Products', 'product'
    );

    INSERT INTO public.catalog_template_versions (
        id, organization_id, template_id,
        version_number, fields
    )
    VALUES (
        v_version, v_org_a, v_template, 1, '[]'::jsonb
    );

    UPDATE public.catalog_template_versions
    SET status = 'active'
    WHERE id = v_version;

    INSERT INTO public.catalog_items (
        id, organization_id, template_version_id,
        name, slug
    )
    VALUES (
        v_item, v_org_a, v_version,
        'Synthetic Drum Kit', 'synthetic-drum-kit'
    );

    INSERT INTO public.commerce_storefronts (
        id, organization_id, name, slug
    )
    VALUES
        (v_store_a, v_org_a, 'Store A', 'store-a'),
        (v_store_b, v_org_b, 'Store B', 'store-b');

    INSERT INTO public.commerce_products (
        id, organization_id, storefront_id, catalog_item_id
    )
    VALUES (
        v_product, v_org_a, v_store_a, v_item
    );

    INSERT INTO public.commerce_variants (
        id, organization_id, product_id,
        sku, name, fulfillment_type, price_cents
    )
    VALUES (
        v_variant, v_org_a, v_product,
        'DRUM-001', 'Digital Download', 'digital', 1900
    );
END;
$$;


-- Activate the synthetic storefront and product.
UPDATE public.catalog_items
SET status = 'published'
WHERE id = current_setting('test.commerce_item')::uuid;

UPDATE public.commerce_storefronts
SET status = 'active'
WHERE id = current_setting('test.commerce_store_a')::uuid;

UPDATE public.commerce_products
SET status = 'active'
WHERE id = current_setting('test.commerce_product')::uuid;

UPDATE public.commerce_variants
SET status = 'active', availability = 'available'
WHERE id = current_setting('test.commerce_variant')::uuid;


-- Create synthetic purchase and asset identifiers.
SELECT set_config(
    'test.commerce_order',
    private.create_commerce_draft_order(
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_store_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        1,
        'buyer@example.test'
    )::text,
    true
);

SELECT set_config(
    'test.commerce_order_item',
    (
        SELECT id::text
        FROM public.commerce_order_items
        WHERE order_id =
            current_setting('test.commerce_order')::uuid
    ),
    true
);

SELECT set_config(
    'test.commerce_asset_a',
    gen_random_uuid()::text,
    true
);

SELECT set_config(
    'test.commerce_asset_b',
    gen_random_uuid()::text,
    true
);

SELECT set_config(
    'test.commerce_entitlement',
    gen_random_uuid()::text,
    true
);

-- Storage is disabled unless explicitly allocated.
INSERT INTO public.commerce_storage_allocations (
    organization_id
)
VALUES (
    current_setting('test.commerce_org_a')::uuid
);

SELECT is(
    (
        SELECT max_bytes
        FROM public.commerce_storage_allocations
        WHERE organization_id =
            current_setting('test.commerce_org_a')::uuid
    ),
    0::bigint,
    'Default commerce storage allocation is zero'
);

SELECT is(
    (
        SELECT enabled
        FROM public.commerce_storage_allocations
        WHERE organization_id =
            current_setting('test.commerce_org_a')::uuid
    ),
    false,
    'Commerce storage is disabled by default'
);

-- Metadata only. No physical objects are uploaded.
INSERT INTO public.commerce_digital_assets (
    id, organization_id, file_name,
    content_type, size_bytes, sha256
)
VALUES
(
    current_setting('test.commerce_asset_a')::uuid,
    current_setting('test.commerce_org_a')::uuid,
    'synthetic-drum-kit.zip',
    'application/zip',
    150000000,
    repeat('a', 64)
),
(
    current_setting('test.commerce_asset_b')::uuid,
    current_setting('test.commerce_org_b')::uuid,
    'synthetic-recipe.pdf',
    'application/pdf',
    1000000,
    repeat('b', 64)
);

SELECT is(
    (
        SELECT status
        FROM public.commerce_digital_assets
        WHERE id =
            current_setting('test.commerce_asset_a')::uuid
    ),
    'draft'::text,
    'Digital asset metadata remains in draft status'
);

SELECT ok(
    (
        SELECT split_part(object_path, '/', 1)
            = organization_id::text
        FROM public.commerce_digital_assets
        WHERE id =
            current_setting('test.commerce_asset_a')::uuid
    ),
    'Generated object path is tenant scoped'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_digital_assets
       SET status = 'reserved'
       WHERE id =
           current_setting('test.commerce_asset_a')::uuid $$,
    '23514', NULL,
    'Storage reservations cannot activate prematurely'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_digital_assets
       SET status = 'ready'
       WHERE id =
           current_setting('test.commerce_asset_a')::uuid $$,
    '23514', NULL,
    'Unverified assets cannot become ready'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_digital_assets
       SET size_bytes = 1
       WHERE id =
           current_setting('test.commerce_asset_a')::uuid $$,
    '23514', NULL,
    'Asset size cannot be rewritten'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_digital_assets
       SET sha256 = repeat('c', 64)
       WHERE id =
           current_setting('test.commerce_asset_a')::uuid $$,
    '23514', NULL,
    'Asset checksum cannot be rewritten'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_digital_assets
       SET version_number = 2
       WHERE id =
           current_setting('test.commerce_asset_a')::uuid $$,
    '23514', NULL,
    'Existing asset version cannot be rewritten'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_digital_assets
       SET organization_id =
           current_setting('test.commerce_org_b')::uuid
       WHERE id =
           current_setting('test.commerce_asset_a')::uuid $$,
    '23514', NULL,
    'Asset organization identity cannot change'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_digital_assets (
        organization_id, file_name,
        content_type, size_bytes, sha256
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        '../invalid.zip',
        'application/zip',
        1000,
        repeat('a', 64)
    ) $$,
    '23514', NULL,
    'File names cannot contain directory traversal'
);

SELECT lives_ok(
    $$ INSERT INTO public.commerce_variant_assets (
        organization_id, variant_id, asset_id
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        current_setting('test.commerce_asset_a')::uuid
    ) $$,
    'Digital variant can reference its own asset metadata'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_variant_assets (
        organization_id, variant_id, asset_id
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        current_setting('test.commerce_asset_b')::uuid
    ) $$,
    '23503', NULL,
    'Cross-tenant asset mappings are rejected'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_variant_assets (
        organization_id, variant_id, asset_id
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        current_setting('test.commerce_asset_a')::uuid
    ) $$,
    '23505', NULL,
    'Duplicate asset mappings are rejected'
);

-- Pending entitlement metadata confers no access.
SELECT lives_ok(
    $$ INSERT INTO public.commerce_entitlements (
        id, organization_id, order_item_id, asset_id
    ) VALUES (
        current_setting('test.commerce_entitlement')::uuid,
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_order_item')::uuid,
        current_setting('test.commerce_asset_a')::uuid
    ) $$,
    'Pending entitlement metadata can be recorded'
);

SELECT is(
    (
        SELECT status
        FROM public.commerce_entitlements
        WHERE id =
            current_setting('test.commerce_entitlement')::uuid
    ),
    'pending'::text,
    'Unpaid purchase entitlement remains pending'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_entitlements
       SET status = 'active', activated_at = now()
       WHERE id =
           current_setting('test.commerce_entitlement')::uuid $$,
    '23514', NULL,
    'Unverified purchase cannot activate entitlement'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_entitlements (
        organization_id, order_item_id, asset_id
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_order_item')::uuid,
        current_setting('test.commerce_asset_b')::uuid
    ) $$,
    '23503', NULL,
    'Cross-tenant purchase entitlement is rejected'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_entitlements (
        organization_id, order_item_id, asset_id
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_order_item')::uuid,
        current_setting('test.commerce_asset_a')::uuid
    ) $$,
    '23505', NULL,
    'Duplicate purchase entitlement is rejected'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_entitlements
       SET asset_id =
           current_setting('test.commerce_asset_b')::uuid
       WHERE id =
           current_setting('test.commerce_entitlement')::uuid $$,
    '23514', NULL,
    'Purchase entitlement asset identity cannot change'
);

SELECT is(
    (
        SELECT count(*)
        FROM storage.buckets
        WHERE id = 'commerce-assets' AND NOT public AND file_size_limit = 52428800
    ),
    1::bigint,
    'Commerce assets use a private bucket with a 50 MiB limit'
);

SELECT ok(
    EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'storage' AND tablename = 'objects'
          AND policyname = 'commerce_assets_no_client_access'
          AND permissive = 'RESTRICTIVE' AND cmd = 'ALL'
          AND roles @> ARRAY['anon','authenticated']::name[]
          AND qual LIKE '%commerce-assets%' AND with_check LIKE '%commerce-assets%'
    ),
    'The private bucket excludes anonymous and authenticated client access'
);

-- Runtime access restrictions.
SET LOCAL ROLE anon;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_digital_assets $$,
    '42501', NULL,
    'Anonymous digital asset access is denied'
);

RESET ROLE;

SET LOCAL ROLE authenticated;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_entitlements $$,
    '42501', NULL,
    'Authenticated entitlement access is denied'
);

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_variant_assets $$,
    '42501', NULL,
    'Authenticated asset mapping access is denied'
);

RESET ROLE;

SET LOCAL ROLE service_role;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_digital_assets $$,
    '42501', NULL,
    'Direct service-role asset access is denied'
);

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_storage_allocations $$,
    '42501', NULL,
    'Direct service-role allocation access is denied'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_entitlements
       SET status = 'active' $$,
    '42501', NULL,
    'Service role cannot directly activate entitlements'
);

RESET ROLE;

-- Exercise expiry on a real reservation without contacting Stripe or uploading a file.
DO $$
DECLARE
    merchant uuid := current_setting('test.commerce_org_a')::uuid;
    variant uuid := current_setting('test.commerce_variant')::uuid;
    asset public.commerce_digital_assets;
BEGIN
    UPDATE public.commerce_storage_allocations SET enabled=true,max_bytes=2000000 WHERE organization_id=merchant;
    INSERT INTO public.commerce_digital_assets(organization_id,file_name,content_type,size_bytes,sha256)
    VALUES(merchant,'expiry-fixture.pdf','application/pdf',1000,repeat('c',64)) RETURNING * INTO asset;
    UPDATE public.commerce_digital_assets SET status='reserved' WHERE id=asset.id;
    INSERT INTO storage.objects(bucket_id,name,metadata)
    VALUES('commerce-assets',asset.object_path,'{"size":1000}');
    UPDATE public.commerce_digital_assets SET status='ready' WHERE id=asset.id;
    INSERT INTO public.commerce_variant_assets(organization_id,variant_id,asset_id) VALUES(merchant,variant,asset.id);
    PERFORM set_config('test.expiry_key',gen_random_uuid()::text,true);
END;
$$;

SELECT ok(NOT has_function_privilege('authenticated',
    'public.commerce_expire_stripe_checkout(uuid,uuid,uuid,text,text,text,text,bigint)','EXECUTE'),
    'A consumer cannot expire a Stripe checkout');

SET LOCAL ROLE service_role;

SELECT set_config('test.expiry_reservation',public.commerce_prepare_checkout(
    current_setting('test.commerce_org_a')::uuid,current_setting('test.commerce_store_a')::uuid,
    current_setting('test.commerce_variant')::uuid,1,'buyer@example.test',
    current_setting('test.expiry_key')::uuid,'acct_expiry')::text,true);

SELECT lives_ok($$SELECT public.commerce_claim_checkout(
    current_setting('test.commerce_org_a')::uuid,current_setting('test.commerce_store_a')::uuid,
    (current_setting('test.expiry_reservation')::jsonb->>'id')::uuid,'acct_expiry')$$,
    'Claim expiry test reservation');
SELECT lives_ok($$SELECT public.commerce_record_checkout_session(
    current_setting('test.commerce_org_a')::uuid,current_setting('test.commerce_store_a')::uuid,
    (current_setting('test.expiry_reservation')::jsonb->>'id')::uuid,
    (current_setting('test.expiry_reservation')::jsonb->>'operation_key')::uuid,'acct_expiry','cs_test_expiry')$$,
    'Record expiry test session');

SELECT throws_ok($$SELECT public.commerce_expire_stripe_checkout(
    current_setting('test.commerce_org_a')::uuid,(current_setting('test.expiry_reservation')::jsonb->>'order_id')::uuid,
    (current_setting('test.expiry_reservation')::jsonb->>'operation_key')::uuid,
    'acct_expiry','cs_test_other','evt_expiry',repeat('d',64),1900)$$,'P0001',NULL,
    'Cannot expire a different session');
SELECT is(public.commerce_expire_stripe_checkout(
    current_setting('test.commerce_org_a')::uuid,(current_setting('test.expiry_reservation')::jsonb->>'order_id')::uuid,
    (current_setting('test.expiry_reservation')::jsonb->>'operation_key')::uuid,
    'acct_expiry','cs_test_expiry','evt_expiry',repeat('d',64),1900)->>'status','cancelled',
    'Verified expiry cancels the draft');
SELECT is(public.commerce_expire_stripe_checkout(
    current_setting('test.commerce_org_a')::uuid,(current_setting('test.expiry_reservation')::jsonb->>'order_id')::uuid,
    (current_setting('test.expiry_reservation')::jsonb->>'operation_key')::uuid,
    'acct_expiry','cs_test_expiry','evt_expiry',repeat('d',64),1900)->>'status','existing',
    'Expiry delivery is idempotent');
SELECT is(public.commerce_prepare_checkout(
    current_setting('test.commerce_org_a')::uuid,current_setting('test.commerce_store_a')::uuid,
    current_setting('test.commerce_variant')::uuid,1,'buyer@example.test',
    current_setting('test.expiry_key')::uuid,'acct_expiry')->>'status','rejected',
    'Repeating an expired checkout does not create a reservation');

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
