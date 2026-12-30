BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(10);

INSERT INTO auth.users (
    id, instance_id, aud, role, email, encrypted_password
)
VALUES (
    '00000000-0000-4000-8000-000000009101',
    '00000000-0000-0000-0000-000000000000',
    'authenticated',
    'authenticated',
    'comm-capacity-owner@example.test',
    ''
);

INSERT INTO public.organizations (id, name, slug)
VALUES (
    '00000000-0000-4000-8000-000000009102',
    'Commercial Capacity Test',
    'comm-capacity-test'
);

INSERT INTO public.organization_members (
    organization_id, user_id, role, status
)
VALUES (
    '00000000-0000-4000-8000-000000009102',
    '00000000-0000-4000-8000-000000009101',
    'owner',
    'active'
);

INSERT INTO public.customers (id, organization_id, name)
VALUES (
    '00000000-0000-4000-8000-000000009103',
    '00000000-0000-4000-8000-000000009102',
    'Capacity Test Customer'
);

INSERT INTO public.leads (
    organization_id, name, status, deleted_at
)
VALUES
(
    '00000000-0000-4000-8000-000000009102',
    'Active Lead', 'new', NULL
),
(
    '00000000-0000-4000-8000-000000009102',
    'Qualified Lead', 'qualified', NULL
),
(
    '00000000-0000-4000-8000-000000009102',
    'Lost Lead', 'lost', NULL
),
(
    '00000000-0000-4000-8000-000000009102',
    'Archived Lead', 'new', now()
);

INSERT INTO public.estimates (organization_id, customer_id)
VALUES (
    '00000000-0000-4000-8000-000000009102',
    '00000000-0000-4000-8000-000000009103'
);

INSERT INTO public.jobs (
    organization_id, customer_id, title
)
VALUES (
    '00000000-0000-4000-8000-000000009102',
    '00000000-0000-4000-8000-000000009103',
    'Capacity Test Job'
);

DELETE FROM public.estimates
WHERE organization_id =
    '00000000-0000-4000-8000-000000009102';

DELETE FROM public.jobs
WHERE organization_id =
    '00000000-0000-4000-8000-000000009102';

SET LOCAL ROLE authenticated;

SELECT set_config(
    'request.jwt.claim.sub',
    '00000000-0000-4000-8000-000000009101',
    true
);

SELECT is(
    (SELECT used
     FROM public.get_organization_subscription_usage(
        '00000000-0000-4000-8000-000000009102'
     ) WHERE resource = 'leads'),
    2::bigint,
    'Dashboard counts only active leads'
);

SELECT is(
    (SELECT resource_limit
     FROM public.get_organization_subscription_usage(
        '00000000-0000-4000-8000-000000009102'
     ) WHERE resource = 'leads'),
    25,
    'Dashboard reports Free active lead allowance'
);

SELECT is(
    (SELECT used_count
     FROM public.get_contact_import_capacity(
        '00000000-0000-4000-8000-000000009102',
        'leads'
     )),
    2::bigint,
    'Import capacity agrees with dashboard lead usage'
);

SELECT is(
    (SELECT remaining_count
     FROM public.get_contact_import_capacity(
        '00000000-0000-4000-8000-000000009102',
        'leads'
     )),
    23::bigint,
    'Import capacity reports 23 remaining leads'
);

SELECT is(
    (SELECT remaining_count
     FROM public.get_contact_import_capacity(
        '00000000-0000-4000-8000-000000009102',
        'customers'
     )),
    49::bigint,
    'Import capacity reports 49 remaining customers'
);

SELECT is(
    (SELECT used
     FROM public.get_organization_subscription_usage(
        '00000000-0000-4000-8000-000000009102'
     ) WHERE resource = 'estimates'),
    1::bigint,
    'Deleted estimates still count toward monthly usage'
);

SELECT is(
    (SELECT used
     FROM public.get_organization_subscription_usage(
        '00000000-0000-4000-8000-000000009102'
     ) WHERE resource = 'jobs'),
    1::bigint,
    'Deleted jobs still count toward monthly usage'
);

SELECT is(
    (SELECT resource_limit
     FROM public.get_organization_subscription_usage(
        '00000000-0000-4000-8000-000000009102'
     ) WHERE resource = 'estimates'),
    5,
    'Dashboard reports five monthly Free estimates'
);

SELECT is(
    (SELECT resource_limit
     FROM public.get_organization_subscription_usage(
        '00000000-0000-4000-8000-000000009102'
     ) WHERE resource = 'jobs'),
    10,
    'Dashboard reports ten monthly Free jobs'
);

SELECT is(
    (SELECT is_unlimited
     FROM public.get_contact_import_capacity(
        '00000000-0000-4000-8000-000000009102',
        'leads'
     )),
    false,
    'Free import capacity is not unlimited'
);

SELECT * FROM finish();

ROLLBACK;