BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(54);

INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password)
VALUES
  ('00000000-0000-4000-8100-000000000001', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'crm-partner-owner@example.test', ''),
  ('00000000-0000-4000-8100-000000000002', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'crm-partner-admin@example.test', ''),
  ('00000000-0000-4000-8100-000000000003', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'crm-partner-support@example.test', ''),
  ('00000000-0000-4000-8100-000000000004', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'crm-partner-operator@example.test', '');

INSERT INTO public.platform_admins (user_id, role)
VALUES
  ('00000000-0000-4000-8100-000000000003', 'support'),
  ('00000000-0000-4000-8100-000000000004', 'admin');

INSERT INTO public.organizations (id, name, slug)
VALUES
  ('00000000-0000-4000-8100-000000000011', 'Synthetic CRM Partner A', 'synthetic-crm-partner-a'),
  ('00000000-0000-4000-8100-000000000012', 'Synthetic CRM Partner B', 'synthetic-crm-partner-b'),
  ('00000000-0000-4000-8100-000000000013', 'Synthetic CRM Partner expired', 'synthetic-crm-partner-expired');

INSERT INTO public.organization_members (organization_id, user_id, role, status)
VALUES
  ('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000001', 'owner', 'active'),
  ('00000000-0000-4000-8100-000000000012', '00000000-0000-4000-8100-000000000002', 'admin', 'active');

INSERT INTO public.stripe_checkout_reservations (organization_id, plan_id)
VALUES ('00000000-0000-4000-8100-000000000012', 'starter');

-- An old grant exercises the expiry resolver without a wall-clock wait.
INSERT INTO private.crm_partner_entitlements (id, organization_id, starts_at, ends_at, agreement_ref, granted_at)
VALUES (
  '00000000-0000-4000-8100-000000000023', '00000000-0000-4000-8100-000000000013',
  now() - interval '2 days', now(), 'test:expired', now() - interval '2 days'
);

SELECT is(private.has_crm_partner_access('00000000-0000-4000-8100-000000000013'), false, 'an ended grant is inactive');
SELECT ok(NOT has_function_privilege('anon', 'public.has_organization_crm_partner_access(uuid)', 'EXECUTE'), 'anon cannot read managed access');
SELECT ok(NOT has_function_privilege('anon', 'public.grant_crm_partner_access(uuid,uuid,timestamptz,timestamptz,text)', 'EXECUTE'), 'anon cannot grant managed access');
SELECT ok(NOT has_function_privilege('service_role', 'public.grant_crm_partner_access(uuid,uuid,timestamptz,timestamptz,text)', 'EXECUTE'), 'the Stripe service role cannot provision access');
SELECT ok(NOT has_table_privilege('service_role', 'private.crm_partner_entitlements', 'INSERT,UPDATE,DELETE'), 'the service role cannot write grant history directly');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8100-000000000001', true);

SELECT is(public.has_organization_crm_partner_access('00000000-0000-4000-8100-000000000011'), false, 'a member can read their own inactive access');
SELECT throws_ok($$
  SELECT public.has_organization_crm_partner_access('00000000-0000-4000-8100-000000000012')
$$, '42501', 'Organization access denied', 'an organization owner cannot read another organization');
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000021', now(), now() + interval '1 day', 'test:first')
$$, '42501', 'Platform administrator access required', 'an organization owner cannot provision their own organization');
SELECT throws_ok($$
  SELECT public.revoke_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000021')
$$, '42501', 'Platform administrator access required', 'an organization owner cannot revoke a grant');
SELECT throws_ok('SELECT * FROM private.crm_partner_entitlements', '42501', NULL, 'ordinary authenticated users cannot read raw entitlements');
SELECT throws_ok('DELETE FROM private.crm_partner_entitlements', '42501', NULL, 'ordinary authenticated users cannot modify raw entitlements');
SELECT is((SELECT count(*) FROM public.platform_admin_audit_logs WHERE action LIKE 'crm_partner_%'), 0::bigint, 'members cannot read entitlement audit events');

SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8100-000000000002', true);
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000012', '00000000-0000-4000-8100-000000000022', now(), now() + interval '1 day', 'test:second')
$$, '42501', 'Platform administrator access required', 'an organization admin cannot provision their own organization');

SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8100-000000000003', true);
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000012', '00000000-0000-4000-8100-000000000022', now(), now() + interval '1 day', 'test:second')
$$, '42501', 'Platform administrator access required', 'a platform support role cannot provision');

SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8100-000000000004', true);
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000012', '00000000-0000-4000-8100-000000000022', now() + interval '1 day', NULL, 'test:second')
$$, 'P0001', 'Reconcile the pending Stripe checkout before granting CRM Partner access', 'an unresolved checkout blocks managed provisioning');
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000021', now(), 'infinity', 'test:first')
$$, '22023', 'Invalid CRM Partner grant period or reference', 'an infinite grant window is rejected');
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000021', now(), now(), 'test:first')
$$, '22023', 'Invalid CRM Partner grant period or reference', 'an empty grant window is rejected');
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000021', now(), now() + interval '1 day', 'name@example.test')
$$, '22023', 'Invalid CRM Partner grant period or reference', 'an email address cannot be used as an opaque reference');
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000021', now() - interval '2 days', now() - interval '1 day', 'test:first')
$$, '22023', 'CRM Partner grant must end in the future', 'a newly requested grant cannot be wholly expired');
SELECT lives_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000013', '00000000-0000-4000-8100-000000000023', now() - interval '2 days', now(), 'test:expired')
$$, 'an exact replay succeeds without reactivating an expired grant');
SELECT lives_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000021', now() - interval '1 hour', now() + interval '1 day', 'test:first')
$$, 'a platform operator can provision an organization they do not belong to');
SELECT lives_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000021', now() - interval '1 hour', now() + interval '1 day', 'test:first')
$$, 'an exact replay succeeds for an active grant');
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000021', now() - interval '1 hour', now() + interval '1 day', 'test:different')
$$, '22023', 'CRM Partner grant ID already used', 'a grant ID cannot be reused for a different reference');
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000012', '00000000-0000-4000-8100-000000000021', now() - interval '1 hour', now() + interval '1 day', 'test:first')
$$, '22023', 'CRM Partner grant ID already used', 'a grant ID cannot be reused for another organization');
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000022', now(), now() + interval '2 days', 'test:overlap')
$$, '22023', 'CRM Partner grant overlaps a pending or active grant', 'overlapping grants are rejected');
SELECT throws_ok($$
  SELECT public.revoke_crm_partner_access('00000000-0000-4000-8100-000000000012', '00000000-0000-4000-8100-000000000021')
$$, 'P0002', 'CRM Partner grant not found', 'an operator cannot revoke a grant under the wrong organization ID');
SELECT is((
  SELECT count(*) FROM public.platform_admin_audit_logs
  WHERE action = 'crm_partner_granted'
    AND actor_user_id = '00000000-0000-4000-8100-000000000004'
    AND organization_id = '00000000-0000-4000-8100-000000000011'
    AND new_values->>'id' = '00000000-0000-4000-8100-000000000021'
), 1::bigint, 'the active grant is audited once with the operator, organization and grant ID');

SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8100-000000000001', true);
SELECT is(public.has_organization_crm_partner_access('00000000-0000-4000-8100-000000000011'), true, 'a member sees active access for their organization');
SELECT is((SELECT count(*) FROM public.platform_admin_audit_logs WHERE action = 'crm_partner_granted'), 0::bigint, 'a member cannot read grant audit history');

RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '', true);
UPDATE public.stripe_checkout_reservations SET status = 'canceled'
WHERE organization_id = '00000000-0000-4000-8100-000000000012';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8100-000000000004', true);
SELECT lives_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000012', '00000000-0000-4000-8100-000000000022', now() + interval '1 day', now() + interval '2 days', 'test:second')
$$, 'an operator can schedule a grant after checkout is reconciled');
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000012', '00000000-0000-4000-8100-000000000024', now() + interval '1 day', now() + interval '3 days', 'test:pending-overlap')
$$, '22023', 'CRM Partner grant overlaps a pending or active grant', 'a scheduled grant also prevents overlap');

SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8100-000000000002', true);
SELECT is(public.has_organization_crm_partner_access('00000000-0000-4000-8100-000000000012'), false, 'a scheduled grant is inactive before its start');
SELECT throws_ok($$
  SELECT public.has_organization_crm_partner_access('00000000-0000-4000-8100-000000000011')
$$, '42501', 'Organization access denied', 'another organization admin cannot read active access across tenants');

SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8100-000000000004', true);
SELECT lives_ok($$
  SELECT public.revoke_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000021')
$$, 'an operator can revoke an active grant');
SELECT lives_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000021', now() - interval '1 hour', now() + interval '1 day', 'test:first')
$$, 'an exact grant replay after revocation succeeds');

SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8100-000000000001', true);
SELECT is(public.has_organization_crm_partner_access('00000000-0000-4000-8100-000000000011'), false, 'replaying a revoked grant cannot restore access');

SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8100-000000000004', true);
SELECT lives_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000025', now(), now() + interval '1 day', 'test:replacement')
$$, 'an operator can provision a replacement grant with a new ID');
SELECT lives_ok($$
  SELECT public.revoke_crm_partner_access('00000000-0000-4000-8100-000000000011', '00000000-0000-4000-8100-000000000021')
$$, 'a stale retry of the old revoke is a no-op');
SELECT is((
  SELECT count(*) FROM public.platform_admin_audit_logs
  WHERE action = 'crm_partner_revoked'
    AND actor_user_id = '00000000-0000-4000-8100-000000000004'
    AND organization_id = '00000000-0000-4000-8100-000000000011'
    AND previous_values->>'id' = '00000000-0000-4000-8100-000000000021'
    AND new_values->>'revoked_at' IS NOT NULL
), 1::bigint, 'revocation records its actor and previous grant once');

RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '', true);
SELECT is(private.has_crm_partner_access('00000000-0000-4000-8100-000000000011'), true, 'a stale revoke cannot affect replacement access');
SELECT is(private.has_crm_partner_access('00000000-0000-4000-8100-000000000013'), false, 'expired access stays inactive after replay');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8100-000000000004', true);
SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000012',
    '00000000-0000-4000-8100-000000000026', now() + interval '1 day', NULL, 'test:overlap-ongoing')
$$, '22023', 'CRM Partner grant overlaps a pending or active grant',
    'an ongoing grant cannot overlap a scheduled fixed term');

SELECT lives_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000012',
    '00000000-0000-4000-8100-000000000026', now() + interval '2 days', NULL, 'test:adjacent')
$$, 'an ongoing grant can begin at the exclusive end of a scheduled fixed term');

SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000012',
    '00000000-0000-4000-8100-000000000027', now() + interval '3 days', now() + interval '4 days', 'test:after')
$$, '22023', 'CRM Partner grant overlaps a pending or active grant',
    'a fixed term cannot begin inside a scheduled ongoing grant');

SELECT lives_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000013',
    '00000000-0000-4000-8100-000000000027', now(), NULL, 'test:ongoing')
$$, 'an ongoing agreement can start after an expired grant');

SELECT lives_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000013',
    '00000000-0000-4000-8100-000000000027', now(), NULL, 'test:ongoing')
$$, 'an exact ongoing grant retry is idempotent');

SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000013',
    '00000000-0000-4000-8100-000000000027', now(), now() + interval '1 day', 'test:ongoing')
$$, '22023', 'CRM Partner grant ID already used', 'an ongoing grant ID cannot be reused with an end');

SELECT throws_ok($$
  SELECT public.grant_crm_partner_access('00000000-0000-4000-8100-000000000013',
    '00000000-0000-4000-8100-000000000028', now() + interval '30 days', NULL, 'test:overlap-ongoing')
$$, '22023', 'CRM Partner grant overlaps a pending or active grant',
    'an ongoing grant blocks another ongoing grant starting later');

SELECT results_eq($$
  SELECT status, ends_at FROM public.list_platform_crm_partner_grants('00000000-0000-4000-8100-000000000013')
  WHERE grant_id = '00000000-0000-4000-8100-000000000027'
$$, $$VALUES ('active'::text, NULL::timestamptz)$$, 'an active ongoing agreement lists a null expiration');

SELECT lives_ok($$
  SELECT public.revoke_crm_partner_access('00000000-0000-4000-8100-000000000013',
    '00000000-0000-4000-8100-000000000027')
$$, 'an active ongoing grant can be revoked');

SELECT results_eq($$
  SELECT status, ends_at FROM public.list_platform_crm_partner_grants('00000000-0000-4000-8100-000000000013')
  WHERE grant_id = '00000000-0000-4000-8100-000000000027'
$$, $$VALUES ('revoked'::text, NULL::timestamptz)$$, 'an ongoing grant retains its duration in revoked history');

SELECT is((
  SELECT count(*) FROM public.platform_admin_audit_logs
  WHERE action IN ('crm_partner_granted', 'crm_partner_revoked')
    AND actor_user_id = '00000000-0000-4000-8100-000000000004'
    AND organization_id = '00000000-0000-4000-8100-000000000013'
    AND new_values->>'id' = '00000000-0000-4000-8100-000000000027'
    AND new_values->'ends_at' = 'null'::jsonb
), 2::bigint, 'ongoing grants and revocations retain null duration and operator in audit history');

RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '', true);
SELECT is(private.has_crm_partner_access('00000000-0000-4000-8100-000000000013'), false,
  'revoking an ongoing grant removes managed access');
SELECT is(private.crm_partner_blocks_paid_upgrade('00000000-0000-4000-8100-000000000013', now()), false,
  'revoking an ongoing grant removes its paid upgrade restriction');

SELECT * FROM finish();
ROLLBACK;
