BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(19);

INSERT INTO auth.users (id, email)
VALUES
  ('00000000-0000-4000-8200-000000000001', 'review-operator@example.test'),
  ('00000000-0000-4000-8200-000000000002', 'review-owner@example.test'),
  ('00000000-0000-4000-8200-000000000003', 'review-support@example.test');

INSERT INTO public.platform_admins (user_id, role) VALUES
  ('00000000-0000-4000-8200-000000000001', 'admin'),
  ('00000000-0000-4000-8200-000000000003', 'support');

INSERT INTO public.organizations (id, name, slug) VALUES
  ('00000000-0000-4000-8200-000000000011', 'Partner first', 'partner-first-test'),
  ('00000000-0000-4000-8200-000000000012', 'Upgrade first', 'upgrade-first-test');

INSERT INTO public.organization_members (organization_id, user_id, role, status)
VALUES ('00000000-0000-4000-8200-000000000011', '00000000-0000-4000-8200-000000000002', 'owner', 'active');

SELECT ok(NOT has_function_privilege('anon', 'public.list_platform_crm_partner_grants(uuid)', 'EXECUTE'),
  'anonymous users cannot execute the operator read');
SELECT ok(NOT has_function_privilege('service_role', 'public.list_platform_crm_partner_grants(uuid)', 'EXECUTE'),
  'billing service role cannot execute the operator read');

SET LOCAL ROLE service_role;
SELECT lives_ok($$
  INSERT INTO public.stripe_subscription_changes (organization_id, stripe_subscription_id, from_plan_id, to_plan_id, change_type)
  VALUES ('00000000-0000-4000-8200-000000000012', 'sub_upgrade_first', 'starter', 'pro', 'upgrade')
$$, 'a workspace without a grant can reserve an upgrade');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8200-000000000001', true);
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8200-000000000012',
    '00000000-0000-4000-8200-000000000022', now() + interval '1 day', now() + interval '2 days', 'test:upgrade-first')
$$, 'P0001', 'Reconcile the pending Stripe upgrade before granting CRM Partner access',
    'a winning upgrade reservation blocks even a scheduled grant');
SELECT lives_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8200-000000000011',
    '00000000-0000-4000-8200-000000000021', now() + interval '1 day', now() + interval '2 days', 'test:partner-first')
$$, 'operator can grant scheduled access to a different workspace');
SELECT results_eq($$
  SELECT status, agreement_ref FROM public.list_platform_crm_partner_grants('00000000-0000-4000-8200-000000000011')
$$, $$VALUES ('scheduled'::text, 'test:partner-first'::text)$$, 'operator can see a scheduled grant without org membership');
SELECT is((SELECT count(*) FROM public.list_platform_crm_partner_grants('00000000-0000-4000-8200-000000000012')),
  0::bigint, 'operator listing does not include other workspaces or failed grants');

SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8200-000000000002', true);
SELECT throws_ok($$
  SELECT public.list_platform_crm_partner_grants('00000000-0000-4000-8200-000000000011')
$$, '42501', 'Platform administrator access required', 'workspace owner cannot read private grant records');
SELECT is(public.has_organization_crm_partner_access('00000000-0000-4000-8200-000000000011'),
  false, 'scheduled grant does not give current managed access');
SELECT is(public.crm_partner_blocks_paid_upgrade('00000000-0000-4000-8200-000000000011'),
  true, 'scheduled grant already blocks new paid upgrade');
SELECT throws_ok($$
  SELECT public.crm_partner_blocks_paid_upgrade('00000000-0000-4000-8200-000000000012')
$$, '42501', 'Workspace owner access required', 'billing gate cannot disclose another workspace');
SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8200-000000000003', true);
SELECT throws_ok($$
  SELECT public.list_platform_crm_partner_grants('00000000-0000-4000-8200-000000000011')
$$, '42501', 'Platform administrator access required', 'platform support cannot read grant details');

SET LOCAL ROLE service_role;
SELECT throws_ok($$
  INSERT INTO public.stripe_subscription_changes (organization_id, stripe_subscription_id, from_plan_id, to_plan_id, change_type)
  VALUES ('00000000-0000-4000-8200-000000000011', 'sub_partner_first', 'starter', 'pro', 'upgrade')
$$, 'P0001', 'CRM Partner access blocks new paid upgrades', 'scheduled grant wins at the reservation boundary');
SELECT lives_ok($$
  UPDATE public.stripe_subscription_changes SET status = 'awaiting_payment', stripe_invoice_id = 'in_synthetic'
  WHERE stripe_subscription_id = 'sub_upgrade_first'
$$, 'existing reservation can record its invoice');
SELECT lives_ok($$
  UPDATE public.stripe_subscription_changes SET status = 'completed'
  WHERE stripe_subscription_id = 'sub_upgrade_first'
$$, 'existing reservation can finish through recovery');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8200-000000000001', true);
SELECT lives_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8200-000000000012',
    '00000000-0000-4000-8200-000000000022', now() - interval '1 day', now() + interval '1 day', 'test:upgrade-first')
$$, 'operator can grant access after upgrade reconciliation');
SELECT lives_ok($$
  SELECT public.revoke_crm_partner_access('00000000-0000-4000-8200-000000000011',
    '00000000-0000-4000-8200-000000000021')
$$, 'operator can revoke a scheduled grant');
SELECT is((SELECT status FROM public.list_platform_crm_partner_grants('00000000-0000-4000-8200-000000000011')),
  'revoked', 'operator can see revoked grant history');

SET LOCAL ROLE service_role;
SELECT lives_ok($$
  INSERT INTO public.stripe_subscription_changes (organization_id, stripe_subscription_id, from_plan_id, to_plan_id, change_type)
  VALUES ('00000000-0000-4000-8200-000000000011', 'sub_after_revoke', 'starter', 'pro', 'upgrade')
$$, 'a revoked grant does not block an otherwise eligible upgrade');

SELECT * FROM finish();
ROLLBACK;
