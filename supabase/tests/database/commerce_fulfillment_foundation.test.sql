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


-- Create a synthetic digital purchase.
SELECT set_config(
    'test.commerce_order',
    private.create_commerce_draft_order(
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_store_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        2,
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
    'test.commerce_supplier_a',
    gen_random_uuid()::text,
    true
);

SELECT set_config(
    'test.commerce_supplier_b',
    gen_random_uuid()::text,
    true
);

SELECT set_config(
    'test.commerce_fulfillment',
    gen_random_uuid()::text,
    true
);

-- Mock suppliers only. No external API calls.
INSERT INTO public.commerce_suppliers (
    id, organization_id, provider,
    name, external_account_ref
)
VALUES
(
    current_setting('test.commerce_supplier_a')::uuid,
    current_setting('test.commerce_org_a')::uuid,
    'test',
    'Synthetic Supplier A',
    'mock-account-a'
),
(
    current_setting('test.commerce_supplier_b')::uuid,
    current_setting('test.commerce_org_b')::uuid,
    'test',
    'Synthetic Supplier B',
    'mock-account-b'
);

SELECT is(
    (
        SELECT status
        FROM public.commerce_suppliers
        WHERE id =
            current_setting('test.commerce_supplier_a')::uuid
    ),
    'inactive'::text,
    'New suppliers are inactive by default'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_supplier_skus (
        organization_id, supplier_id, variant_id,
        external_product_ref, external_variant_ref
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_supplier_b')::uuid,
        current_setting('test.commerce_variant')::uuid,
        'mock-product', 'mock-variant'
    ) $$,
    '23503', NULL,
    'Cross-tenant supplier mappings are rejected'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_supplier_skus (
        organization_id, supplier_id, variant_id,
        external_product_ref, external_variant_ref
    ) VALUES (
        current_setting('test.commerce_org_b')::uuid,
        current_setting('test.commerce_supplier_b')::uuid,
        current_setting('test.commerce_variant')::uuid,
        'mock-product', 'mock-variant'
    ) $$,
    '23503', NULL,
    'Cross-tenant variant mappings are rejected'
);

-- Privileged synthetic allocation.
-- This does not represent verified payment or delivery.
SELECT lives_ok(
    $$ INSERT INTO public.commerce_fulfillments (
        id, organization_id, order_item_id,
        fulfillment_type, quantity
    ) VALUES (
        current_setting('test.commerce_fulfillment')::uuid,
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_order_item')::uuid,
        'digital', 1
    ) $$,
    'Valid synthetic fulfillment allocation succeeds'
);

SELECT is(
    (
        SELECT status
        FROM public.commerce_fulfillments
        WHERE id =
            current_setting('test.commerce_fulfillment')::uuid
    ),
    'pending'::text,
    'New fulfillment remains pending'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_fulfillments (
        organization_id, order_item_id,
        fulfillment_type, quantity
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_order_item')::uuid,
        'digital', 2
    ) $$,
    '23514', NULL,
    'Allocation cannot exceed purchased quantity'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_fulfillments (
        organization_id, order_item_id,
        fulfillment_type, quantity
    ) VALUES (
        current_setting('test.commerce_org_b')::uuid,
        current_setting('test.commerce_order_item')::uuid,
        'digital', 1
    ) $$,
    '23503', NULL,
    'Cross-tenant fulfillment is rejected'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_fulfillments (
        organization_id, order_item_id,
        fulfillment_type, quantity
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_order_item')::uuid,
        'manual', 1
    ) $$,
    '23514', NULL,
    'Fulfillment type must match the purchase snapshot'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_fulfillments (
        organization_id, order_item_id,
        supplier_id, fulfillment_type, quantity
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_order_item')::uuid,
        current_setting('test.commerce_supplier_a')::uuid,
        'digital', 1
    ) $$,
    '23514', NULL,
    'Digital fulfillment cannot reference a physical supplier'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_shipments (
        organization_id, fulfillment_id
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_fulfillment')::uuid
    ) $$,
    '23514', NULL,
    'Digital purchases cannot generate shipments'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_fulfillments
       SET quantity = 2
       WHERE id =
           current_setting('test.commerce_fulfillment')::uuid $$,
    '23514', NULL,
    'Allocated fulfillment quantity cannot be rewritten'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_fulfillments
       SET idempotency_key = gen_random_uuid()
       WHERE id =
           current_setting('test.commerce_fulfillment')::uuid $$,
    '23514', NULL,
    'Fulfillment idempotency identity cannot change'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_fulfillments (
        organization_id, order_item_id,
        fulfillment_type, quantity, idempotency_key
    )
    SELECT
        organization_id, order_item_id,
        fulfillment_type, 1, idempotency_key
    FROM public.commerce_fulfillments
    WHERE id =
        current_setting('test.commerce_fulfillment')::uuid $$,
    '23505', NULL,
    'Duplicate fulfillment idempotency keys are rejected'
);

SELECT lives_ok(
    $$ INSERT INTO public.commerce_fulfillments (
        organization_id, order_item_id,
        fulfillment_type, quantity
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_order_item')::uuid,
        'digital', 1
    ) $$,
    'Remaining purchased quantity can be allocated'
);

SELECT is(
    (
        SELECT sum(quantity)
        FROM public.commerce_fulfillments
        WHERE order_item_id =
            current_setting('test.commerce_order_item')::uuid
    ),
    2::bigint,
    'Total allocation matches purchased quantity'
);

-- Runtime access remains denied.
SET LOCAL ROLE anon;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_fulfillments $$,
    '42501', NULL,
    'Anonymous fulfillment access is denied'
);

RESET ROLE;

SET LOCAL ROLE authenticated;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_suppliers $$,
    '42501', NULL,
    'Authenticated supplier access is denied'
);

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_shipments $$,
    '42501', NULL,
    'Authenticated shipment access is denied'
);

RESET ROLE;

SET LOCAL ROLE service_role;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_fulfillments $$,
    '42501', NULL,
    'Direct service-role fulfillment access is denied'
);

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_supplier_skus $$,
    '42501', NULL,
    'Direct service-role supplier mapping access is denied'
);

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
