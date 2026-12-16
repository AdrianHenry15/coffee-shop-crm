BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(6);

INSERT INTO auth.users (id, aud, role, email, encrypted_password)
VALUES ('11000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated',
        'subscription-access@example.invalid', '');

INSERT INTO public.organizations (id, name, slug)
SELECT ('11000000-0000-4000-8001-' || lpad(fixture::text, 12, '0'))::uuid,
       'Subscription Access ' || fixture, 'subscription-access-' || fixture
FROM generate_series(1, 12) AS fixture;

INSERT INTO public.organization_members (organization_id, user_id, role, status)
SELECT id, '11000000-0000-4000-8000-000000000001', 'member',
       CASE WHEN slug = 'subscription-access-11' THEN 'suspended' ELSE 'active' END
FROM public.organizations
WHERE slug LIKE 'subscription-access-%' AND slug <> 'subscription-access-10';

UPDATE public.organization_subscriptions
SET plan_id = 'starter'
WHERE organization_id = '11000000-0000-4000-8001-000000000002';

UPDATE public.organization_subscriptions
SET plan_id = 'pro'
WHERE organization_id IN (
  '11000000-0000-4000-8001-000000000003', '11000000-0000-4000-8001-000000000012'
);

UPDATE public.organization_subscriptions SET status = 'past_due'
WHERE organization_id = '11000000-0000-4000-8001-000000000009';

INSERT INTO public.organization_benefits (organization_id, partner_granted_at)
VALUES
  ('11000000-0000-4000-8001-000000000004', now()),
  ('11000000-0000-4000-8001-000000000009', now()),
  ('11000000-0000-4000-8001-000000000012', now());

INSERT INTO private.crm_partner_entitlements (
  id, organization_id, starts_at, ends_at, agreement_ref, granted_at, revoked_at
)
SELECT ('11000000-0000-4000-8002-' || lpad(fixture::text, 12, '0'))::uuid,
       ('11000000-0000-4000-8001-' || lpad(fixture::text, 12, '0'))::uuid,
       now() + start_offset, now() + end_offset, 'synthetic', now(), revoked_at
FROM (VALUES
  (5,  interval '-1 day',  NULL,              NULL::timestamptz),
  (6,  interval '1 day',   NULL,              NULL),
  (7,  interval '-2 days', interval '-1 day', NULL),
  (8,  interval '-1 day',  NULL,              now()),
  (12, interval '-1 day',  interval '1 day',  NULL)
) AS grants(fixture, start_offset, end_offset, revoked_at);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '11000000-0000-4000-8000-000000000001', true);

SELECT results_eq(
  $$
    SELECT fixture, access.managed_partner_access, access.legacy_benefit_level,
           access.paid_upgrades_blocked, access.capacity_available,
           ARRAY[access.catalog_templates, access.catalog_versions_per_template,
                 access.catalog_items, access.catalog_image_slots, access.catalog_sections_per_item]
    FROM unnest(ARRAY[1, 2, 3, 4, 5, 6, 7, 8, 9, 12]) AS fixture
    CROSS JOIN LATERAL public.get_organization_subscription_access(
      ('11000000-0000-4000-8001-' || lpad(fixture::text, 12, '0'))::uuid
    ) AS access
    ORDER BY fixture
  $$,
  $$ VALUES
    (1,  false, 'standard', false, true,  ARRAY[5,20,25,20,30]),
    (2,  false, 'standard', false, true,  ARRAY[25,50,250,200,30]),
    (3,  false, 'standard', false, true,  ARRAY[100,100,1000,1000,30]),
    (4,  false, 'partner',  false, true,  ARRAY[25,50,250,500,30]),
    (5,  true,  'standard', true,  true,  ARRAY[100,100,1000,1000,30]),
    (6,  false, 'standard', true,  true,  ARRAY[5,20,25,20,30]),
    (7,  false, 'standard', false, true,  ARRAY[5,20,25,20,30]),
    (8,  false, 'standard', false, true,  ARRAY[5,20,25,20,30]),
    (9,  false, 'standard', false, false, ARRAY[NULL,NULL,NULL,NULL,NULL]::integer[]),
    (12, true,  'partner',  true,  true,  ARRAY[100,100,1000,1000,30])
  $$,
  'Workspace members see effective access, scheduled restrictions and enforced catalog limits'
);

SELECT results_eq(
  $$
    SELECT fixture, array_agg(resource_limit ORDER BY resource)
    FROM unnest(ARRAY[4, 5, 12]) AS fixture
    CROSS JOIN LATERAL public.get_organization_subscription_usage(
      ('11000000-0000-4000-8001-' || lpad(fixture::text, 12, '0'))::uuid
    )
    GROUP BY fixture ORDER BY fixture
  $$,
  $$ VALUES
    (4,  ARRAY[250,100,100,250,3]),
    (5,  ARRAY[5000,250,250,3000,10]),
    (12, ARRAY[NULL,NULL,NULL,NULL,25]::integer[])
  $$,
  'CRM usage reports Legacy and Managed allowances and preserves existing Pro capacity'
);

SELECT throws_ok(
  $$ SELECT * FROM public.get_organization_subscription_access('11000000-0000-4000-8001-000000000010') $$,
  '42501', 'Organization access denied', 'Another workspace cannot be inspected'
);
SELECT throws_ok(
  $$ SELECT * FROM public.get_organization_subscription_access('11000000-0000-4000-8001-000000000011') $$,
  '42501', 'Organization access denied', 'A suspended member cannot inspect access'
);
SELECT ok(
  NOT has_function_privilege('service_role', 'public.get_organization_subscription_access(uuid)', 'EXECUTE'),
  'The read uses the workspace member context'
);

SET LOCAL ROLE anon;
SELECT throws_ok(
  $$ SELECT * FROM public.get_organization_subscription_access('11000000-0000-4000-8001-000000000001') $$,
  '42501', 'permission denied for function get_organization_subscription_access',
  'Anonymous users cannot execute the read'
);

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
