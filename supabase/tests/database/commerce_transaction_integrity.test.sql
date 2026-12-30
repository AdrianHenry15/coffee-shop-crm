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


SELECT set_config(
    'test.commerce_request_key',
    gen_random_uuid()::text,
    true
);

SELECT set_config(
    'test.commerce_failed_key',
    gen_random_uuid()::text,
    true
);

SELECT set_config(
    'test.commerce_event',
    gen_random_uuid()::text,
    true
);

SELECT set_config(
    'test.commerce_operation',
    gen_random_uuid()::text,
    true
);

-- Initial idempotent checkout request.
SELECT lives_ok(
    $$ SELECT set_config(
        'test.commerce_order',
        private.create_commerce_draft_order_once(
            current_setting('test.commerce_org_a')::uuid,
            current_setting('test.commerce_store_a')::uuid,
            current_setting('test.commerce_variant')::uuid,
            2,
            'buyer@example.test',
            current_setting('test.commerce_request_key')::uuid
        )::text,
        true
    ) $$,
    'Initial idempotent order request succeeds'
);

SELECT is(
    private.create_commerce_draft_order_once(
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_store_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        2,
        'buyer@example.test',
        current_setting('test.commerce_request_key')::uuid
    ),
    current_setting('test.commerce_order')::uuid,
    'Repeated request returns the original order'
);

SELECT is(
    (
        SELECT count(*)
        FROM public.commerce_orders
        WHERE organization_id =
            current_setting('test.commerce_org_a')::uuid
    ),
    1::bigint,
    'Repeated checkout does not create duplicate orders'
);

SELECT is(
    (
        SELECT count(*)
        FROM public.commerce_idempotency_requests
        WHERE organization_id =
            current_setting('test.commerce_org_a')::uuid
    ),
    1::bigint,
    'Repeated checkout creates only one ledger record'
);

SELECT throws_ok(
    $$ SELECT private.create_commerce_draft_order_once(
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_store_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        3,
        'buyer@example.test',
        current_setting('test.commerce_request_key')::uuid
    ) $$,
    '22023', NULL,
    'Reused key with different quantity is rejected'
);

SELECT throws_ok(
    $$ SELECT private.create_commerce_draft_order_once(
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_store_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        2,
        'different@example.test',
        current_setting('test.commerce_request_key')::uuid
    ) $$,
    '22023', NULL,
    'Reused key with different customer is rejected'
);

-- Preserve original transaction pricing.
UPDATE public.commerce_variants
SET price_cents = 2400
WHERE id =
    current_setting('test.commerce_variant')::uuid;

SELECT is(
    private.create_commerce_draft_order_once(
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_store_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        2,
        'buyer@example.test',
        current_setting('test.commerce_request_key')::uuid
    ),
    current_setting('test.commerce_order')::uuid,
    'Price changes do not invalidate an identical retry'
);

SELECT is(
    (
        SELECT total_cents
        FROM public.commerce_orders
        WHERE id =
            current_setting('test.commerce_order')::uuid
    ),
    3800::bigint,
    'Original transaction total remains unchanged'
);

-- Independent checkout request.
SELECT lives_ok(
    $$ SELECT private.create_commerce_draft_order_once(
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_store_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        2,
        'buyer@example.test',
        gen_random_uuid()
    ) $$,
    'New request key creates an independent order'
);

SELECT is(
    (
        SELECT count(*)
        FROM public.commerce_orders
        WHERE organization_id =
            current_setting('test.commerce_org_a')::uuid
    ),
    2::bigint,
    'Independent checkout creates exactly one additional order'
);

-- Failed requests must not persist ledger records.
UPDATE public.commerce_variants
SET availability = 'unavailable'
WHERE id =
    current_setting('test.commerce_variant')::uuid;

SELECT throws_ok(
    $$ SELECT private.create_commerce_draft_order_once(
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_store_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        1,
        'buyer@example.test',
        current_setting('test.commerce_failed_key')::uuid
    ) $$,
    '22023', NULL,
    'Unavailable variant cannot create a new order'
);

SELECT is(
    (
        SELECT count(*)
        FROM public.commerce_idempotency_requests
        WHERE idempotency_key =
            current_setting('test.commerce_failed_key')::uuid
    ),
    0::bigint,
    'Failed request leaves no idempotency record'
);

SELECT is(
    (
        SELECT count(*)
        FROM public.commerce_orders
        WHERE organization_id =
            current_setting('test.commerce_org_a')::uuid
    ),
    2::bigint,
    'Failed request leaves no additional order'
);

UPDATE public.commerce_variants
SET availability = 'available'
WHERE id =
    current_setting('test.commerce_variant')::uuid;

SELECT lives_ok(
    $$ SELECT private.create_commerce_draft_order_once(
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_store_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        1,
        'buyer@example.test',
        current_setting('test.commerce_failed_key')::uuid
    ) $$,
    'Previously failed key can succeed after availability returns'
);

-- Synthetic provider event. Not a verified payment.
SELECT lives_ok(
    $$ INSERT INTO public.commerce_provider_events (
        organization_id, provider,
        provider_account_ref, provider_event_ref,
        event_type, payload_sha256
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        'stripe',
        'acct_mock',
        current_setting('test.commerce_event'),
        'payment_intent.succeeded',
        repeat('a', 64)
    ) $$,
    'Synthetic provider event can be recorded'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_provider_events (
        organization_id, provider,
        provider_account_ref, provider_event_ref,
        event_type, payload_sha256
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        'stripe',
        'acct_mock',
        current_setting('test.commerce_event'),
        'payment_intent.succeeded',
        repeat('a', 64)
    ) $$,
    '23505', NULL,
    'Duplicate provider event is rejected'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_provider_events (
        organization_id, provider,
        provider_account_ref, provider_event_ref,
        event_type, payload_sha256
    ) VALUES (
        current_setting('test.commerce_org_b')::uuid,
        'stripe',
        'acct_mock',
        current_setting('test.commerce_event'),
        'payment_intent.succeeded',
        repeat('a', 64)
    ) $$,
    '23505', NULL,
    'Provider event cannot be replayed under another tenant'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_provider_events
       SET payload_sha256 = repeat('b', 64)
       WHERE provider_event_ref =
           current_setting('test.commerce_event') $$,
    '23514', NULL,
    'Recorded provider event cannot be rewritten'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_provider_events (
        organization_id, provider,
        provider_account_ref, provider_event_ref,
        event_type, payload_sha256, environment
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        'stripe',
        'acct_mock',
        gen_random_uuid()::text,
        'payment_intent.succeeded',
        repeat('a', 64),
        'live'
    ) $$,
    '23514', NULL,
    'Live provider events remain disabled'
);

-- Durable outbox foundation.
SELECT lives_ok(
    $$ INSERT INTO public.commerce_outbox (
        organization_id, order_id,
        operation, operation_key
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_order')::uuid,
        'create_payment_session',
        current_setting('test.commerce_operation')::uuid
    ) $$,
    'Synthetic outbox operation can be recorded'
);

SELECT is(
    (
        SELECT status
        FROM public.commerce_outbox
        WHERE operation_key =
            current_setting('test.commerce_operation')::uuid
    ),
    'held'::text,
    'External operation remains held'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_outbox (
        organization_id, order_id,
        operation, operation_key
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_order')::uuid,
        'create_payment_session',
        current_setting('test.commerce_operation')::uuid
    ) $$,
    '23505', NULL,
    'Duplicate external operation is rejected'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_outbox (
        organization_id, order_id,
        operation, operation_key
    ) VALUES (
        current_setting('test.commerce_org_b')::uuid,
        current_setting('test.commerce_order')::uuid,
        'create_payment_session',
        gen_random_uuid()
    ) $$,
    '23503', NULL,
    'Cross-tenant external operation is rejected'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_outbox
       SET status = 'processing'
       WHERE operation_key =
           current_setting('test.commerce_operation')::uuid $$,
    '23514', NULL,
    'External operation dispatch remains disabled'
);

SELECT throws_ok(
    $$ DELETE FROM public.commerce_idempotency_requests
       WHERE idempotency_key =
           current_setting('test.commerce_request_key')::uuid $$,
    '23514', NULL,
    'Idempotency ledger cannot be deleted directly'
);

SELECT is(
    (
        SELECT count(*)
        FROM public.commerce_payments
        WHERE organization_id =
            current_setting('test.commerce_org_a')::uuid
    ),
    0::bigint,
    'Unverified events do not create payment records'
);

-- Runtime permissions.
SELECT ok(
    NOT has_function_privilege(
        'anon',
        'private.create_commerce_draft_order_once(uuid,uuid,uuid,integer,text,uuid)',
        'EXECUTE'
    ),
    'Anonymous callers cannot execute internal checkout'
);

SELECT ok(
    NOT has_function_privilege(
        'authenticated',
        'private.create_commerce_draft_order_once(uuid,uuid,uuid,integer,text,uuid)',
        'EXECUTE'
    ),
    'Authenticated callers cannot execute internal checkout'
);

SELECT ok(
    NOT has_function_privilege(
        'service_role',
        'private.create_commerce_draft_order_once(uuid,uuid,uuid,integer,text,uuid)',
        'EXECUTE'
    ),
    'Service role cannot directly execute internal checkout'
);

SET LOCAL ROLE anon;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_idempotency_requests $$,
    '42501', NULL,
    'Anonymous ledger access is denied'
);

RESET ROLE;

SET LOCAL ROLE authenticated;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_provider_events $$,
    '42501', NULL,
    'Authenticated provider event access is denied'
);

RESET ROLE;

SET LOCAL ROLE service_role;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_outbox $$,
    '42501', NULL,
    'Direct service-role outbox access is denied'
);

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
