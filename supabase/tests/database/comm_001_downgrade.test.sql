BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(18);

INSERT INTO organizations(id, name, slug)
VALUES ('00000000-0000-4000-8000-000000009601', 'Downgrade fixture', 'downgrade-fixture');
UPDATE organization_subscriptions SET plan_id = 'pro', status = 'active',
  stripe_customer_id = 'cus_fixture', stripe_subscription_id = 'sub_fixture',
  stripe_price_id = 'price_pro', stripe_subscription_status = 'active'
WHERE organization_id = '00000000-0000-4000-8000-000000009601';

INSERT INTO private.legacy_subscription_entitlements
  (organization_id, plan_id, stripe_subscription_id, stripe_price_id)
VALUES ('00000000-0000-4000-8000-000000009601', 'pro', 'sub_fixture', 'price_pro');

INSERT INTO customers(organization_id, name)
SELECT '00000000-0000-4000-8000-000000009601', 'Synthetic ' || n
FROM generate_series(1, 501) n;
INSERT INTO stripe_subscription_changes
  (id, organization_id, stripe_subscription_id, from_plan_id, to_plan_id,
   change_type, status, stripe_schedule_id, effective_at)
VALUES ('00000000-0000-4000-8000-000000009602', '00000000-0000-4000-8000-000000009601',
  'sub_fixture', 'pro', 'starter', 'downgrade', 'scheduled', 'sched_fixture', '2027-01-01 UTC');

SELECT ok(NOT has_function_privilege('authenticated',
  'public.complete_stripe_subscription_downgrade(uuid,text,text,text,text,timestamptz)', 'EXECUTE'),
  'Authenticated users cannot complete a downgrade');
SELECT ok(NOT has_function_privilege('anon',
  'public.complete_stripe_subscription_downgrade(uuid,text,text,text,text,timestamptz)', 'EXECUTE'),
  'Anonymous users cannot complete a downgrade');
SELECT throws_ok($$INSERT INTO stripe_subscription_changes
  (organization_id, stripe_subscription_id, from_plan_id, to_plan_id, change_type)
  VALUES ('00000000-0000-4000-8000-000000009601', 'sub_fixture', 'pro', 'starter', 'downgrade')$$,
  '23505', NULL, 'Only one open change');
SELECT lives_ok($$SELECT sync_stripe_subscription('cus_fixture','sub_fixture','price_pro','pro','active')$$,
  'Ordinary synchronization preserves the scheduled plan');
SELECT is((SELECT plan_id FROM organization_subscriptions WHERE stripe_subscription_id = 'sub_fixture'),
  'pro', 'Pro remains active before renewal');
SELECT is(private.get_effective_subscription_limit('00000000-0000-4000-8000-000000009601','jobs'),
  NULL::integer, 'Grandfathering remains before renewal');

SELECT throws_ok($$SELECT complete_stripe_subscription_downgrade('00000000-0000-4000-8000-000000009602',
  'cus_other','sub_fixture','sched_fixture','price_starter','2027-01-01 UTC')$$,
  'P0001', 'Downgrade verification failed', 'Reject foreign customer');
SELECT throws_ok($$SELECT complete_stripe_subscription_downgrade('00000000-0000-4000-8000-000000009602',
  'cus_fixture','sub_fixture','sched_other','price_starter','2027-01-01 UTC')$$,
  'P0001', 'Downgrade verification failed', 'Reject foreign schedule');
SELECT throws_ok($$SELECT complete_stripe_subscription_downgrade('00000000-0000-4000-8000-000000009602',
  'cus_fixture','sub_fixture','sched_fixture','price_starter','2026-12-31 UTC')$$,
  'P0001', 'Downgrade verification failed', 'Reject early transition');
SELECT lives_ok($$SELECT complete_stripe_subscription_downgrade('00000000-0000-4000-8000-000000009602',
  'cus_fixture','sub_fixture','sched_fixture','price_starter','2027-01-01 UTC')$$, 'Apply at renewal');
SELECT lives_ok($$SELECT complete_stripe_subscription_downgrade('00000000-0000-4000-8000-000000009602',
  'cus_fixture','sub_fixture','sched_fixture','price_starter','2027-01-01 UTC')$$, 'Replay is safe');
SELECT is(private.get_effective_subscription_limit('00000000-0000-4000-8000-000000009601','jobs'),
  100, 'Voluntary downgrade activates commercial Starter');
SELECT is((SELECT count(*) FROM customers WHERE organization_id = '00000000-0000-4000-8000-000000009601'),
  501::bigint, 'Above-limit customers are retained');
SELECT throws_ok($$INSERT INTO customers(organization_id,name)
  VALUES ('00000000-0000-4000-8000-000000009601','New customer')$$,
  'P0001', 'Subscription limit reached for customers', 'New customer blocked above limit');
INSERT INTO organization_benefits (organization_id, partner_granted_at)
VALUES ('00000000-0000-4000-8000-000000009601', now() - interval '1 day');
SELECT is(private.get_effective_subscription_limit('00000000-0000-4000-8000-000000009601','customers'),
  2500, 'Partner retains contractual Starter capacity');

UPDATE organization_subscriptions SET plan_id = 'pro', stripe_price_id = 'price_pro'
WHERE stripe_subscription_id = 'sub_fixture';
INSERT INTO stripe_subscription_changes
  (organization_id, stripe_subscription_id, from_plan_id, to_plan_id,
   change_type, status, stripe_schedule_id, effective_at)
VALUES ('00000000-0000-4000-8000-000000009601', 'sub_fixture', 'pro', 'starter',
  'downgrade', 'scheduled', 'sched_next', '2027-02-01 UTC');
SELECT lives_ok($$SELECT sync_stripe_subscription('cus_fixture','sub_fixture','price_pro','pro','canceled')$$,
  'Cancellation takes precedence over a scheduled downgrade');
SELECT is((SELECT status FROM stripe_subscription_changes WHERE stripe_schedule_id = 'sched_next'),
  'canceled', 'Pending downgrade is canceled');
SELECT is((SELECT plan_id FROM organization_subscriptions WHERE stripe_subscription_id = 'sub_fixture'),
  'free', 'Cancellation returns the native plan to Free');
SELECT * FROM finish();
ROLLBACK;
