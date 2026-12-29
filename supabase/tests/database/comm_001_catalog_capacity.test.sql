BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(10);

SELECT is(
    (SELECT max_items FROM private.catalog_capacity_limits
     WHERE plan_id = 'free'),
    10,
    'Free commercial catalog allowance'
);

SELECT is(
    (SELECT max_items FROM private.catalog_capacity_limits
     WHERE plan_id = 'starter'),
    100,
    'Starter commercial catalog allowance'
);

SELECT is(
    (SELECT max_items FROM private.catalog_capacity_limits
     WHERE plan_id = 'pro'),
    1000,
    'Pro commercial catalog allowance'
);

INSERT INTO public.organizations (id, name, slug)
VALUES (
    '00000000-0000-4000-8000-000000009501',
    'Commercial Catalog Regression',
    'comm-catalog-regression'
);

SELECT is(
    private.get_catalog_capacity_limit(
        '00000000-0000-4000-8000-000000009501',
        'items'
    ),
    10,
    'Free organization receives commercial allowance'
);

UPDATE public.organization_subscriptions
SET
    plan_id = 'starter',
    status = 'active',
    stripe_customer_id = 'cus_comm_catalog',
    stripe_subscription_id = 'sub_comm_catalog',
    stripe_price_id = 'price_comm_catalog_starter',
    stripe_subscription_status = 'active'
WHERE organization_id =
    '00000000-0000-4000-8000-000000009501';

SELECT is(
    private.get_catalog_capacity_limit(
        '00000000-0000-4000-8000-000000009501',
        'items'
    ),
    100,
    'New Starter receives commercial allowance'
);

INSERT INTO private.legacy_subscription_entitlements (
    organization_id,
    plan_id,
    stripe_subscription_id,
    stripe_price_id
)
VALUES (
    '00000000-0000-4000-8000-000000009501',
    'starter',
    'sub_comm_catalog',
    'price_comm_catalog_starter'
);

SELECT is(
    private.get_catalog_capacity_limit(
        '00000000-0000-4000-8000-000000009501',
        'items'
    ),
    250,
    'Legacy Starter retains original catalog allowance'
);

SELECT public.sync_stripe_subscription(
    'cus_comm_catalog',
    'sub_comm_catalog',
    'price_comm_catalog_starter',
    'starter',
    'past_due'
);

SELECT is(
    private.get_catalog_capacity_limit(
        '00000000-0000-4000-8000-000000009501',
        'items'
    ),
    10,
    'Payment failure applies Free catalog allowance'
);

SELECT public.sync_stripe_subscription(
    'cus_comm_catalog',
    'sub_comm_catalog',
    'price_comm_catalog_starter',
    'starter',
    'active'
);

SELECT is(
    private.get_catalog_capacity_limit(
        '00000000-0000-4000-8000-000000009501',
        'items'
    ),
    250,
    'Payment recovery restores legacy catalog allowance'
);

SELECT public.sync_stripe_subscription(
    'cus_comm_catalog',
    'sub_comm_catalog',
    'price_comm_catalog_starter',
    'starter',
    'canceled'
);

SELECT is(
    private.get_catalog_capacity_limit(
        '00000000-0000-4000-8000-000000009501',
        'items'
    ),
    10,
    'Cancellation restores Free catalog allowance'
);

SELECT ok(
    NOT EXISTS (
        SELECT 1
        FROM private.legacy_subscription_entitlements
        WHERE organization_id =
            '00000000-0000-4000-8000-000000009501'
    ),
    'Cancellation removes grandfathered entitlement'
);

SELECT * FROM finish();

ROLLBACK;