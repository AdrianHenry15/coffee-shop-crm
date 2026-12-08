BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(30);

-- Synthetic fixtures test the capacity and billing paths independently of
-- operator provisioning, which has its own authorization and audit tests.
INSERT INTO public.organizations (id, name, slug)
VALUES
  ('10000000-0000-4000-8000-000000000001', 'Managed Partner Fixture', 'managed-partner-capacity'),
  ('10000000-0000-4000-8000-000000000002', 'Paid Partner Fixture', 'paid-partner-capacity'),
  ('10000000-0000-4000-8000-000000000003', 'Separate Workspace Fixture', 'separate-partner-capacity');

INSERT INTO private.crm_partner_entitlements (
  id, organization_id, starts_at, ends_at, agreement_ref, granted_at
)
VALUES
  ('20000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001',
   now() - interval '1 day', now() + interval '1 day', 'fixture-managed', now()),
  ('20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000002',
   now() - interval '1 day', now() + interval '1 day', 'fixture-paid', now());

INSERT INTO auth.users (id, aud, role, email, encrypted_password)
SELECT
  ('30000000-0000-4000-8000-' || lpad(seat::text, 12, '0'))::uuid,
  'authenticated', 'authenticated', 'seat-' || seat || '@example.invalid', ''
FROM generate_series(1, 11) AS seat;

-- Simulate unavailable billing with a stale paid plan ID. Only managed
-- access should contribute capacity during this period.
UPDATE public.organization_subscriptions
SET plan_id = 'pro', status = 'past_due'
WHERE organization_id = '10000000-0000-4000-8000-000000000001';

SELECT results_eq(
  $$
    SELECT resource, private.get_effective_subscription_limit(
      '10000000-0000-4000-8000-000000000001', resource
    )
    FROM unnest(ARRAY['members', 'customers', 'leads', 'estimates', 'jobs']) AS resource
  $$,
  $$ VALUES ('members', 10), ('customers', 5000), ('leads', 3000), ('estimates', 250), ('jobs', 250) $$,
  'Managed Partner has finite CRM allowances even when Stripe is unavailable'
);

SELECT results_eq(
  $$
    SELECT resource, private.get_catalog_capacity_limit(
      '10000000-0000-4000-8000-000000000001', resource
    )
    FROM unnest(ARRAY['templates', 'template_versions', 'items', 'image_slots', 'sections']) AS resource
  $$,
  $$ VALUES ('templates', 100), ('template_versions', 100), ('items', 1000), ('image_slots', 1000), ('sections', 30) $$,
  'Managed Partner has finite Pro-equivalent catalog allowances'
);

SELECT lives_ok(
  $$
    INSERT INTO public.organization_members (organization_id, user_id, role, status)
    SELECT
      '10000000-0000-4000-8000-000000000001'::uuid,
      ('30000000-0000-4000-8000-' || lpad(seat::text, 12, '0'))::uuid,
      CASE WHEN seat = 1 THEN 'owner' WHEN seat = 2 THEN 'admin' ELSE 'member' END,
      'active'
    FROM generate_series(1, 10) AS seat
  $$,
  'Managed Partner supports ten active seats across ordinary workspace roles'
);

SELECT throws_ok(
  $$
    INSERT INTO public.organization_members (organization_id, user_id, role, status)
    VALUES ('10000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000011', 'member', 'active')
  $$,
  'P0001', 'Subscription limit reached for organization_members',
  'Managed Partner rejects an eleventh active member'
);

INSERT INTO public.organization_members (organization_id, user_id, role, status)
VALUES ('10000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000011', 'member', 'suspended');

SELECT throws_ok(
  $$
    UPDATE public.organization_members
    SET status = 'active'
    WHERE organization_id = '10000000-0000-4000-8000-000000000001'
      AND user_id = '30000000-0000-4000-8000-000000000011'
  $$,
  'P0001', 'Subscription limit reached for organization_members',
  'Managed Partner also enforces the seat limit on reactivation'
);

SELECT lives_ok(
  $$
    INSERT INTO public.customers (organization_id, name)
    SELECT '10000000-0000-4000-8000-000000000001'::uuid, 'Synthetic Customer ' || number
    FROM generate_series(1, 26) AS number
  $$,
  'The customer insert trigger permits managed usage above Free capacity'
);

SELECT lives_ok(
  $$
    INSERT INTO public.catalog_templates (organization_id, name, kind)
    SELECT '10000000-0000-4000-8000-000000000001'::uuid, 'Synthetic Template ' || number, 'product'
    FROM generate_series(1, 6) AS number
  $$,
  'The catalog insert trigger permits managed usage above Free capacity'
);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '30000000-0000-4000-8000-000000000001', true);

SELECT results_eq(
  $$
    SELECT resource_limit, used_count, remaining_count, is_unlimited
    FROM public.get_contact_import_capacity('10000000-0000-4000-8000-000000000001', 'customers')
  $$,
  $$ VALUES (5000, 26::bigint, 4974::bigint, false) $$,
  'Contact import reports the real managed allowance to the workspace owner'
);

SELECT is(
  (
    SELECT resource_limit
    FROM public.get_organization_subscription_usage('10000000-0000-4000-8000-000000000001')
    WHERE resource = 'members'
  ),
  10, 'Workspace usage reports the same member limit as enforcement'
);

SELECT throws_ok(
  $$ SELECT * FROM public.get_contact_import_capacity('10000000-0000-4000-8000-000000000002', 'customers') $$,
  '42501', 'Organization access denied',
  'A Partner workspace owner cannot inspect import allowances for a separate workspace'
);

RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '', true);

SELECT is(
  private.get_effective_subscription_limit('10000000-0000-4000-8000-000000000003', 'members'),
  1, 'A separate workspace retains its Free member limit'
);

SET LOCAL ROLE service_role;

SELECT throws_ok(
  $$
    INSERT INTO public.stripe_checkout_reservations (organization_id, plan_id)
    VALUES ('10000000-0000-4000-8000-000000000001', 'pro')
  $$,
  'P0001', 'CRM access is managed by Third Generation Studios',
  'The trusted checkout writer cannot start a new purchase with current managed access'
);

SELECT lives_ok(
  $$
    INSERT INTO public.stripe_checkout_reservations (organization_id, plan_id)
    VALUES ('10000000-0000-4000-8000-000000000003', 'starter')
  $$,
  'An unrelated workspace can still start checkout'
);

RESET ROLE;

UPDATE public.organization_subscriptions
SET plan_id = 'starter', stripe_customer_id = 'cus_crm_partner_fixture',
    stripe_subscription_id = 'sub_crm_partner_fixture', stripe_price_id = 'price_starter_fixture',
    stripe_subscription_status = 'active'
WHERE organization_id = '10000000-0000-4000-8000-000000000002';

SELECT results_eq(
  $$
    SELECT resource, private.get_effective_subscription_limit(
      '10000000-0000-4000-8000-000000000002', resource
    )
    FROM unnest(ARRAY['members', 'customers', 'estimates']) AS resource
  $$,
  $$ VALUES ('members', 10), ('customers', 5000), ('estimates', NULL::integer) $$,
  'Managed capacity extends Starter and preserves already purchased unlimited estimates'
);

-- A separate, existing Pro subscription is represented as a verified local billing fixture.
UPDATE public.organization_subscriptions
SET plan_id = 'pro', stripe_price_id = 'price_pro_fixture'
WHERE organization_id = '10000000-0000-4000-8000-000000000002';

SELECT is(
  private.get_effective_subscription_limit('10000000-0000-4000-8000-000000000002', 'customers'),
  NULL::integer, 'Managed access preserves the existing paid Pro customer allowance'
);

SELECT set_config(
  'test.crm_partner_stripe_isolation',
  to_jsonb(entitlement)::text,
  true
)
FROM private.crm_partner_entitlements AS entitlement
WHERE id = '20000000-0000-4000-8000-000000000002';

SET LOCAL ROLE service_role;

SELECT lives_ok(
  $$
    SELECT public.sync_stripe_subscription(
      'cus_crm_partner_fixture', 'sub_crm_partner_fixture', 'price_pro_fixture', 'pro', 'past_due'
    );
    SELECT public.sync_stripe_subscription(
      'cus_crm_partner_fixture', 'sub_crm_partner_fixture', 'price_pro_fixture', 'pro', 'past_due'
    );
  $$,
  'Duplicate verified payment failure updates complete through the existing sync RPC'
);

RESET ROLE;

SELECT results_eq(
  $$
    SELECT plan_id, stripe_subscription_status,
      private.get_effective_subscription_limit(organization_id, 'customers')
    FROM public.organization_subscriptions
    WHERE organization_id = '10000000-0000-4000-8000-000000000002'
  $$,
  $$ VALUES ('free', 'past_due', 5000) $$,
  'Payment failure drops the paid allowance while managed access remains usable'
);

SET LOCAL ROLE service_role;

SELECT lives_ok(
  $$
    SELECT public.sync_stripe_subscription(
      'cus_crm_partner_fixture', 'sub_crm_partner_fixture', 'price_pro_fixture', 'pro', 'canceled'
    );
    SELECT public.sync_stripe_subscription(
      'cus_crm_partner_fixture', 'sub_unrelated_fixture', 'price_pro_fixture', 'pro', 'active'
    );
  $$,
  'Cancellation and a stale update for a different subscription use the existing sync path'
);

RESET ROLE;

SELECT results_eq(
  $$
    SELECT plan_id, stripe_subscription_status,
      private.get_effective_subscription_limit(organization_id, 'members')
    FROM public.organization_subscriptions
    WHERE organization_id = '10000000-0000-4000-8000-000000000002'
  $$,
  $$ VALUES ('free', 'canceled', 10) $$,
  'Cancellation returns separate billing to Free while the managed grant supplies seats'
);

SELECT is(
  to_jsonb(entitlement),
  current_setting('test.crm_partner_stripe_isolation')::jsonb,
  'Stripe sync leaves the full managed entitlement record unchanged'
)
FROM private.crm_partner_entitlements AS entitlement
WHERE id = '20000000-0000-4000-8000-000000000002';

UPDATE public.organization_subscriptions
SET plan_id = 'pro', stripe_subscription_id = 'sub_replacement_partner_fixture',
    stripe_subscription_status = 'active'
WHERE organization_id = '10000000-0000-4000-8000-000000000002';

SELECT set_config('test.crm_partner_paid_before_revoke', to_jsonb(billing)::text, true)
FROM public.organization_subscriptions AS billing
WHERE organization_id = '10000000-0000-4000-8000-000000000002';

INSERT INTO public.platform_admins (user_id, role)
VALUES ('30000000-0000-4000-8000-000000000011', 'admin');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '30000000-0000-4000-8000-000000000011', true);

SELECT lives_ok(
  $$
    SELECT public.revoke_crm_partner_access(
      '10000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002'
    );
  $$,
  'A platform operator can revoke managed access alongside an independent paid plan'
);

RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '', true);

SELECT is(
  to_jsonb(billing),
  current_setting('test.crm_partner_paid_before_revoke')::jsonb,
  'Revoking managed access leaves an independent Pro subscription unchanged'
)
FROM public.organization_subscriptions AS billing
WHERE organization_id = '10000000-0000-4000-8000-000000000002';

SELECT is(
  private.get_effective_subscription_limit('10000000-0000-4000-8000-000000000002', 'customers'),
  NULL::integer, 'A workspace returns to its paid Pro allowances after revocation'
);

-- Simulate the end of the managed-only workspace term without waiting.
UPDATE public.organization_subscriptions SET plan_id = 'free', status = 'active'
WHERE organization_id = '10000000-0000-4000-8000-000000000001';

UPDATE private.crm_partner_entitlements SET ends_at = now() - interval '1 hour'
WHERE id = '20000000-0000-4000-8000-000000000001';

SELECT is(
  private.get_effective_subscription_limit('10000000-0000-4000-8000-000000000001', 'customers'),
  25, 'An expired grant returns to the Free customer allowance'
);

SELECT results_eq(
  $$
    SELECT
      (SELECT count(*) FROM public.organization_members WHERE organization_id = workspace.id AND status = 'active'),
      (SELECT count(*) FROM public.customers WHERE organization_id = workspace.id),
      (SELECT count(*) FROM public.catalog_templates WHERE organization_id = workspace.id)
    FROM public.organizations AS workspace
    WHERE id = '10000000-0000-4000-8000-000000000001'
  $$,
  $$ VALUES (10::bigint, 26::bigint, 6::bigint) $$,
  'Expiry preserves existing members, customers and catalog records above Free capacity'
);

SELECT throws_ok(
  $$
    INSERT INTO public.customers (organization_id, name)
    VALUES ('10000000-0000-4000-8000-000000000001', 'Over Free Capacity')
  $$,
  'P0001', 'Subscription limit reached for customers',
  'Expiry prevents growth beyond the restored customer allowance'
);

SELECT throws_ok(
  $$
    INSERT INTO public.catalog_templates (organization_id, name, kind)
    VALUES ('10000000-0000-4000-8000-000000000001', 'Over Free Capacity', 'product')
  $$,
  'P0001', 'Catalog limit reached for templates',
  'Expiry prevents growth beyond the restored catalog allowance'
);

SET LOCAL ROLE service_role;

SELECT lives_ok(
  $$
    INSERT INTO public.stripe_checkout_reservations (organization_id, plan_id)
    VALUES ('10000000-0000-4000-8000-000000000001', 'starter')
  $$,
  'A workspace can start a new paid checkout after its managed grant expires'
);

RESET ROLE;

SELECT ok(
  NOT private.has_crm_partner_access('10000000-0000-4000-8000-000000000001'),
  'An expired grant does not reactivate when paid checkout begins'
);

SELECT ok(
  NOT private.has_crm_partner_access('10000000-0000-4000-8000-000000000003'),
  'The independent workspace gains no entitlement from the other two workspaces'
);

SELECT * FROM finish();
ROLLBACK;
