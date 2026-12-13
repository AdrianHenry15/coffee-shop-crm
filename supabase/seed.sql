
-- Local development fixtures only.
-- Never execute against a hosted database.

BEGIN;

-- =========================================================
-- Synthetic organizations
-- =========================================================

INSERT INTO public.organizations (id, name, slug)
VALUES
    (
        '6ab08c9a-b8d4-4b2b-82c7-0187765707ff',
        'Demo Workshop',
        'local-demo-workshop'
    ),
    (
        'de100000-0000-4000-8000-000000000001',
        'Third Generation Studios',
        'third-generation-studios'
    ),
    (
        'de100000-0000-4000-8000-000000000002',
        'Eckert Golf',
        'eckert-golf'
    )
ON CONFLICT (id) DO NOTHING;


-- =========================================================
-- Development subscription capacity
-- =========================================================

UPDATE public.organization_subscriptions
SET
    plan_id = 'pro',
    status = 'active'
WHERE organization_id IN (
    'de100000-0000-4000-8000-000000000001',
    'de100000-0000-4000-8000-000000000002'
);


-- =========================================================
-- Synthetic authentication accounts
-- Password: LocalDemoOnly2026!
-- =========================================================

INSERT INTO auth.users (
    id,
    instance_id,
    aud,
    role,
    email,
    encrypted_password,
    email_confirmed_at,
    raw_app_meta_data,
    raw_user_meta_data,
    confirmation_token,
    recovery_token,
    email_change_token_new,
    email_change,
    created_at,
    updated_at
)
SELECT
    fixture.id,
    '00000000-0000-0000-0000-000000000000'::uuid,
    'authenticated',
    'authenticated',
    fixture.email,
    extensions.crypt(
        'LocalDemoOnly2026!',
        extensions.gen_salt('bf')
    ),
    now(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    jsonb_build_object(
        'first_name', fixture.first_name,
        'last_name', fixture.last_name,
        'legal_accepted', true,
        'terms_version', '2026-11-03',
        'privacy_version', '2026-11-03'
    ),
    '',
    '',
    '',
    '',
    now(),
    now()
FROM (
    VALUES
        (
            'de200000-0000-4000-8000-000000000001'::uuid,
            'tgs-admin@example.test',
            'TGS',
            'Admin'
        ),
        (
            'de200000-0000-4000-8000-000000000002'::uuid,
            'eckert@example.test',
            'Demo',
            'Owner'
        ),
        (
            'de200000-0000-4000-8000-000000000003'::uuid,
            'eckert-member@example.test',
            'Demo',
            'Member'
        ),
        (
            'de200000-0000-4000-8000-000000000004'::uuid,
            'outsider@example.test',
            'Demo',
            'Outsider'
        )
) AS fixture(id, email, first_name, last_name)
ON CONFLICT (id) DO NOTHING;


-- =========================================================
-- Email authentication identities
-- =========================================================

INSERT INTO auth.identities (
    id,
    user_id,
    provider_id,
    identity_data,
    provider,
    last_sign_in_at,
    created_at,
    updated_at
)
SELECT
    gen_random_uuid(),
    u.id,
    u.id::text,
    jsonb_build_object(
        'sub', u.id::text,
        'email', u.email,
        'email_verified', true,
        'phone_verified', false
    ),
    'email',
    now(),
    now(),
    now()
FROM auth.users u
WHERE u.id IN (
    'de200000-0000-4000-8000-000000000001',
    'de200000-0000-4000-8000-000000000002',
    'de200000-0000-4000-8000-000000000003',
    'de200000-0000-4000-8000-000000000004'
)
ON CONFLICT (provider_id, provider) DO NOTHING;


-- =========================================================
-- Workspace memberships
-- =========================================================

INSERT INTO public.organization_members (
    organization_id,
    user_id,
    role,
    status
)
VALUES
    (
        'de100000-0000-4000-8000-000000000001',
        'de200000-0000-4000-8000-000000000001',
        'owner',
        'active'
    ),
    (
        'de100000-0000-4000-8000-000000000002',
        'de200000-0000-4000-8000-000000000002',
        'owner',
        'active'
    ),
    (
        'de100000-0000-4000-8000-000000000002',
        'de200000-0000-4000-8000-000000000003',
        'member',
        'active'
    ),
    (
        '6ab08c9a-b8d4-4b2b-82c7-0187765707ff',
        'de200000-0000-4000-8000-000000000004',
        'owner',
        'active'
    )
ON CONFLICT DO NOTHING;


-- =========================================================
-- TGS platform administration
-- =========================================================

INSERT INTO public.platform_admins (
    user_id,
    role
)
VALUES (
    'de200000-0000-4000-8000-000000000001',
    'owner'
)
ON CONFLICT DO NOTHING;


-- =========================================================
-- Synthetic customer fixtures
-- =========================================================

INSERT INTO public.customers (
    id,
    organization_id,
    name,
    email
)
VALUES
    (
        '1afd0b22-d606-402a-b4a7-527b74ccd128',
        '6ab08c9a-b8d4-4b2b-82c7-0187765707ff',
        'Demo Customer',
        'customer@example.invalid'
    ),
    (
        'de300000-0000-4000-8000-000000000001',
        'de100000-0000-4000-8000-000000000001',
        'Demo Website Client',
        'website-client@example.test'
    ),
    (
        'de300000-0000-4000-8000-000000000002',
        'de100000-0000-4000-8000-000000000002',
        'Demo Equipment Customer',
        'equipment-client@example.test'
    )
ON CONFLICT (id) DO NOTHING;

COMMIT;
