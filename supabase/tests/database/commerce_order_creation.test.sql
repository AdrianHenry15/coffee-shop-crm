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

-- Preserve the existing CRM contact count.
SELECT set_config(
    'test.commerce_customer_count',
    (
        SELECT count(*)::text
        FROM public.customers
        WHERE organization_id =
            current_setting('test.commerce_org_a')::uuid
    ),
    true
);

SELECT lives_ok(
    $$ SELECT set_config(
        'test.commerce_order',
        private.create_commerce_draft_order(
            current_setting('test.commerce_org_a')::uuid,
            current_setting('test.commerce_store_a')::uuid,
            current_setting('test.commerce_variant')::uuid,
            2,
            'buyer@example.test'
        )::text,
        true
    ) $$,
    'Valid digital draft order is created'
);

SELECT is(
    (SELECT total_cents FROM public.commerce_orders
     WHERE id = current_setting('test.commerce_order')::uuid),
    3800::bigint,
    'Order total uses authoritative variant pricing'
);

SELECT is(
    (SELECT status FROM public.commerce_orders
     WHERE id = current_setting('test.commerce_order')::uuid),
    'draft'::text,
    'Order remains an unpaid draft'
);

SELECT is(
    (SELECT count(*) FROM public.commerce_order_items
     WHERE order_id = current_setting('test.commerce_order')::uuid),
    1::bigint,
    'Exactly one purchase snapshot is created'
);

SELECT is(
    (SELECT line_total_cents FROM public.commerce_order_items
     WHERE order_id = current_setting('test.commerce_order')::uuid),
    3800::bigint,
    'Snapshot line total is calculated correctly'
);

SELECT is(
    (SELECT count(*) FROM public.customers
     WHERE organization_id =
        current_setting('test.commerce_org_a')::uuid),
    current_setting('test.commerce_customer_count')::bigint,
    'Retail orders do not consume CRM customer capacity'
);

SELECT is(
    (SELECT count(*) FROM public.commerce_payments
     WHERE order_id = current_setting('test.commerce_order')::uuid),
    0::bigint,
    'Draft order does not create a payment'
);

UPDATE public.commerce_variants
SET price_cents = 2400
WHERE id = current_setting('test.commerce_variant')::uuid;

SELECT is(
    (SELECT unit_price_cents FROM public.commerce_order_items
     WHERE order_id = current_setting('test.commerce_order')::uuid),
    1900::bigint,
    'Catalog price changes preserve historical purchase prices'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_order_items
       SET unit_price_cents = 1
       WHERE order_id =
           current_setting('test.commerce_order')::uuid $$,
    '23514', NULL,
    'Purchase snapshots cannot be modified'
);

SELECT throws_ok(
    $$ DELETE FROM public.commerce_order_items
       WHERE order_id =
           current_setting('test.commerce_order')::uuid $$,
    '23514', NULL,
    'Purchase snapshots cannot be deleted'
);

SELECT throws_ok(
    $$ SELECT private.create_commerce_draft_order(
        current_setting('test.commerce_org_b')::uuid,
        current_setting('test.commerce_store_b')::uuid,
        current_setting('test.commerce_variant')::uuid,
        1, 'buyer@example.test'
    ) $$,
    '22023', NULL,
    'Cross-tenant order creation is rejected'
);

SELECT throws_ok(
    $$ SELECT private.create_commerce_draft_order(
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_store_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        0, 'buyer@example.test'
    ) $$,
    '22023', NULL,
    'Invalid quantities are rejected'
);

SELECT throws_ok(
    $$ SELECT private.create_commerce_draft_order(
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_store_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        1, 'invalid-email'
    ) $$,
    '22023', NULL,
    'Invalid customer email is rejected'
);

UPDATE public.commerce_variants
SET availability = 'unavailable'
WHERE id = current_setting('test.commerce_variant')::uuid;

SELECT throws_ok(
    $$ SELECT private.create_commerce_draft_order(
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_store_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        1, 'buyer@example.test'
    ) $$,
    '22023', NULL,
    'Unavailable variants cannot be ordered'
);

SELECT is(
    (SELECT count(*) FROM public.commerce_orders
     WHERE organization_id =
        current_setting('test.commerce_org_a')::uuid),
    1::bigint,
    'Rejected requests leave no partial orders'
);

SELECT ok(
    NOT has_function_privilege(
        'authenticated',
        'private.create_commerce_draft_order(uuid,uuid,uuid,integer,text)',
        'EXECUTE'
    ),
    'Authenticated users cannot execute internal order creation'
);

SELECT ok(
    NOT has_function_privilege(
        'anon',
        'private.create_commerce_draft_order(uuid,uuid,uuid,integer,text)',
        'EXECUTE'
    ),
    'Anonymous users cannot execute internal order creation'
);

SELECT ok(
    NOT has_function_privilege(
        'service_role',
        'private.create_commerce_draft_order(uuid,uuid,uuid,integer,text)',
        'EXECUTE'
    ),
    'Service role cannot bypass the checkout authorization gate'
);

SET LOCAL ROLE service_role;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_orders $$,
    '42501', NULL,
    'Direct service-role access to financial tables is denied'
);

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
