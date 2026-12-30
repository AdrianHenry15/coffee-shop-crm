BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(12);

INSERT INTO public.organizations (id, name, slug)
VALUES (
    '00000000-0000-4000-8000-000000009201',
    'Legacy Entitlement Regression',
    'comm-legacy-regression'
);

UPDATE public.organization_subscriptions
SET
    plan_id = 'starter',
    status = 'active',
    stripe_customer_id = 'cus_comm_regression',
    stripe_subscription_id = 'sub_comm_regression',
    stripe_price_id = 'price_comm_legacy',
    stripe_subscription_status = 'active'
WHERE organization_id =
    '00000000-0000-4000-8000-000000009201';

INSERT INTO private.legacy_subscription_entitlements (
    organization_id,
    plan_id,
    stripe_subscription_id,
    stripe_price_id
)
VALUES (
    '00000000-0000-4000-8000-000000009201',
    'starter',
    'sub_comm_regression',
    'price_comm_legacy'
);

SELECT is(
    private.get_effective_subscription_limit(
        '00000000-0000-4000-8000-000000009201',
        'estimates'
    ),
    NULL::integer,
    'Legacy Starter retains unlimited estimates'
);

SELECT is(
    private.get_effective_subscription_limit(
        '00000000-0000-4000-8000-000000009201',
        'jobs'
    ),
    NULL::integer,
    'Legacy Starter retains unlimited jobs'
);

SELECT public.sync_stripe_subscription(
    'cus_comm_regression',
    'sub_comm_regression',
    'price_comm_legacy',
    'starter',
    'past_due'
);

SELECT is(
    private.get_effective_subscription_limit(
        '00000000-0000-4000-8000-000000009201',
        'estimates'
    ),
    5,
    'Ordinary payment failure restores Free capacity'
);

SELECT ok(
    EXISTS (
        SELECT 1
        FROM private.legacy_subscription_entitlements
        WHERE organization_id =
            '00000000-0000-4000-8000-000000009201'
    ),
    'Recoverable payment failure retains grandfathering'
);

SELECT public.sync_stripe_subscription(
    'cus_comm_regression',
    'sub_comm_regression',
    'price_comm_legacy',
    'starter',
    'active'
);

SELECT is(
    private.get_effective_subscription_limit(
        '00000000-0000-4000-8000-000000009201',
        'estimates'
    ),
    NULL::integer,
    'Payment recovery restores unlimited estimates'
);

INSERT INTO public.stripe_subscription_changes (
    organization_id,
    stripe_subscription_id,
    from_plan_id,
    to_plan_id,
    change_type,
    status,
    stripe_invoice_id
)
VALUES (
    '00000000-0000-4000-8000-000000009201',
    'sub_comm_regression',
    'starter',
    'pro',
    'upgrade',
    'awaiting_payment',
    'in_comm_regression'
);

SELECT public.sync_stripe_subscription(
    'cus_comm_regression',
    'sub_comm_regression',
    'price_comm_new_pro',
    'pro',
    'past_due'
);

SELECT is(
    private.get_effective_subscription_limit(
        '00000000-0000-4000-8000-000000009201',
        'estimates'
    ),
    NULL::integer,
    'Pending upgrade preserves legacy estimates'
);

SELECT is(
    private.get_effective_subscription_limit(
        '00000000-0000-4000-8000-000000009201',
        'jobs'
    ),
    NULL::integer,
    'Pending upgrade preserves legacy jobs'
);

SELECT public.complete_stripe_subscription_upgrade(
    (
        SELECT id
        FROM public.stripe_subscription_changes
        WHERE stripe_invoice_id = 'in_comm_regression'
    ),
    'cus_comm_regression',
    'sub_comm_regression',
    'in_comm_regression',
    'price_comm_new_pro'
);

SELECT ok(
    NOT EXISTS (
        SELECT 1
        FROM private.legacy_subscription_entitlements
        WHERE organization_id =
            '00000000-0000-4000-8000-000000009201'
    ),
    'Completed upgrade revokes grandfathering'
);

SELECT is(
    private.get_effective_subscription_limit(
        '00000000-0000-4000-8000-000000009201',
        'estimates'
    ),
    500,
    'Completed upgrade activates commercial Pro estimates'
);

SELECT is(
    private.get_effective_subscription_limit(
        '00000000-0000-4000-8000-000000009201',
        'jobs'
    ),
    500,
    'Completed upgrade activates commercial Pro jobs'
);

SELECT public.sync_stripe_subscription(
    'cus_comm_regression',
    'sub_comm_regression',
    'price_comm_new_pro',
    'pro',
    'canceled'
);

SELECT is(
    private.get_effective_subscription_limit(
        '00000000-0000-4000-8000-000000009201',
        'estimates'
    ),
    5,
    'Cancellation restores Free estimates'
);

SELECT is(
    private.get_effective_subscription_limit(
        '00000000-0000-4000-8000-000000009201',
        'jobs'
    ),
    10,
    'Cancellation restores Free jobs'
);

SELECT * FROM finish();

ROLLBACK;