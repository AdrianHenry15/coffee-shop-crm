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

-- Anonymous access must be denied.
SET LOCAL ROLE anon;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_storefronts $$,
    '42501', NULL,
    'Anonymous users cannot read storefronts'
);

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_products $$,
    '42501', NULL,
    'Anonymous users cannot read products'
);

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_variants $$,
    '42501', NULL,
    'Anonymous users cannot read variants'
);

RESET ROLE;

-- Organization owner.
SET LOCAL ROLE authenticated;

SELECT set_config(
    'request.jwt.claim.sub',
    current_setting('test.commerce_owner'),
    true
);

SELECT is(
    (SELECT count(*) FROM public.commerce_storefronts),
    1::bigint,
    'Owner sees only their own storefront'
);

SELECT is(
    (SELECT count(*) FROM public.commerce_products),
    1::bigint,
    'Owner sees their own product'
);

SELECT is(
    (SELECT count(*) FROM public.commerce_variants),
    1::bigint,
    'Owner sees their own variant'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_variants SET price_cents = 1 $$,
    '42501', NULL,
    'Owner cannot directly change retail pricing'
);

SELECT throws_ok(
    $$ DELETE FROM public.commerce_products $$,
    '42501', NULL,
    'Owner cannot directly delete commerce products'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_storefronts
       (organization_id, name, slug)
       VALUES (
           current_setting('test.commerce_org_a')::uuid,
           'Unauthorized Store', 'unauthorized-store'
       ) $$,
    '42501', NULL,
    'Owner cannot directly create storefronts'
);

-- Regular organization member.
SELECT set_config(
    'request.jwt.claim.sub',
    current_setting('test.commerce_member'),
    true
);

SELECT is(
    (SELECT count(*) FROM public.commerce_storefronts),
    0::bigint,
    'Regular member cannot read commerce configuration'
);

SELECT is(
    (SELECT count(*) FROM public.commerce_products),
    0::bigint,
    'Regular member cannot read commerce products'
);

SELECT is(
    (SELECT count(*) FROM public.commerce_variants),
    0::bigint,
    'Regular member cannot read commerce variants'
);

-- Owner of a different organization.
SELECT set_config(
    'request.jwt.claim.sub',
    current_setting('test.commerce_outsider'),
    true
);

SELECT is(
    (SELECT count(*) FROM public.commerce_storefronts),
    1::bigint,
    'Other organization owner sees their own storefront'
);

SELECT is(
    (SELECT count(*) FROM public.commerce_products),
    0::bigint,
    'Other organization cannot read private products'
);

SELECT is(
    (SELECT count(*) FROM public.commerce_variants),
    0::bigint,
    'Other organization cannot read private variants'
);

RESET ROLE;

-- Privileged writes must still respect tenant constraints.
SET LOCAL ROLE service_role;

SELECT throws_ok(
    $$ INSERT INTO public.commerce_products (
           organization_id, storefront_id, catalog_item_id
       ) VALUES (
           current_setting('test.commerce_org_b')::uuid,
           current_setting('test.commerce_store_b')::uuid,
           current_setting('test.commerce_item')::uuid
       ) $$,
    '23503', NULL,
    'Cross-tenant catalog references are rejected'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_variants (
           organization_id, product_id, sku,
           name, fulfillment_type, price_cents
       ) VALUES (
           current_setting('test.commerce_org_b')::uuid,
           current_setting('test.commerce_product')::uuid,
           'CROSS-TENANT', 'Invalid Variant', 'digital', 100
       ) $$,
    '23503', NULL,
    'Cross-tenant variant references are rejected'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_variants
       SET price_cents = -1
       WHERE id = current_setting('test.commerce_variant')::uuid $$,
    '23514', NULL,
    'Negative retail prices are rejected'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_variants
       SET currency = 'EUR'
       WHERE id = current_setting('test.commerce_variant')::uuid $$,
    '23514', NULL,
    'Unsupported initial currency is rejected'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_variants
       SET organization_id =
           current_setting('test.commerce_org_b')::uuid
       WHERE id = current_setting('test.commerce_variant')::uuid $$,
    '23514', NULL,
    'Variant organization identity cannot change'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_products
       SET storefront_id =
           current_setting('test.commerce_store_b')::uuid
       WHERE id = current_setting('test.commerce_product')::uuid $$,
    '23514', NULL,
    'Product storefront identity cannot change'
);

SELECT lives_ok(
    $$ UPDATE public.commerce_variants
       SET price_cents = 2400
       WHERE id = current_setting('test.commerce_variant')::uuid $$,
    'Privileged server can update valid pricing'
);

SELECT is(
    (SELECT price_cents FROM public.commerce_variants
     WHERE id = current_setting('test.commerce_variant')::uuid),
    2400::bigint,
    'Server-authorized price is persisted'
);

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
