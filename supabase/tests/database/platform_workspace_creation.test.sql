BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(25);

DO $$
DECLARE
  v_admin uuid := gen_random_uuid();
  v_user uuid := gen_random_uuid();
  v_unverified_admin uuid := gen_random_uuid();
  v_existing_org uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (
    id,
    instance_id,
    aud,
    role,
    email,
    encrypted_password,
    email_confirmed_at
  )
  VALUES
    (
      v_admin,
      '00000000-0000-0000-0000-000000000000',
      'authenticated',
      'authenticated',
      'platform-admin-' || v_admin::text || '@test.local',
      '',
      now()
    ),
    (
      v_user,
      '00000000-0000-0000-0000-000000000000',
      'authenticated',
      'authenticated',
      'ordinary-user-' || v_user::text || '@test.local',
      '',
      now()
    ),
    (
      v_unverified_admin,
      '00000000-0000-0000-0000-000000000000',
      'authenticated',
      'authenticated',
      'unverified-admin-' || v_unverified_admin::text || '@test.local',
      '',
      NULL
    );

  INSERT INTO public.platform_admins (user_id, role)
  VALUES
    (v_admin, 'admin'),
    (v_unverified_admin, 'admin');

  -- The administrator already belongs to another workspace.
  INSERT INTO public.organizations (id, name, slug)
  VALUES (
    v_existing_org,
    'Existing Administrator Workspace',
    'existing-' || v_existing_org::text
  );

  INSERT INTO public.organization_members (
    organization_id, user_id, role, status
  )
  VALUES (
    v_existing_org, v_admin, 'owner', 'active'
  );

  PERFORM set_config('test.platform_actor', v_admin::text, true);
  PERFORM set_config('test.platform_user', v_user::text, true);
  PERFORM set_config(
    'test.platform_unverified',
    v_unverified_admin::text,
    true
  );
  PERFORM set_config(
    'test.platform_existing_org',
    v_existing_org::text,
    true
  );
END;
$$;

-- Test helper: JWT identity still comes from request.jwt.claim.sub.
CREATE FUNCTION pg_temp.create_platform_fixture(
  p_request_id uuid DEFAULT '00000000-0000-4000-8000-000000000001',
  p_name text DEFAULT 'Prepared Client',
  p_slug text DEFAULT NULL,
  p_email text DEFAULT 'business@example.com',
  p_timezone text DEFAULT 'America/New_York'
)
RETURNS uuid
LANGUAGE sql
AS $$
  SELECT public.create_platform_workspace(
    p_request_id,
    p_name,
    coalesce(
      p_slug,
      'prepared-' || current_setting('test.platform_actor')
    ),
    p_email,
    p_timezone
  );
$$;

-- 1–2: Function execution grants.
SELECT ok(
  NOT has_function_privilege(
    'anon',
    'public.create_platform_workspace(uuid,text,text,text,text)',
    'EXECUTE'
  ),
  'Anonymous role cannot execute workspace creation'
);

SELECT ok(
  has_function_privilege(
    'authenticated',
    'public.create_platform_workspace(uuid,text,text,text,text)',
    'EXECUTE'
  ),
  'Authenticated role can call the guarded RPC'
);

-- 3: Missing identity.
SELECT set_config('request.jwt.claim.sub', '', true);

SELECT throws_ok(
  $$ SELECT pg_temp.create_platform_fixture(); $$,
  '42501',
  'Authentication required',
  'An authenticated identity is required'
);

-- 4: Ordinary account.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.platform_user'),
  true
);

SELECT throws_ok(
  $$ SELECT pg_temp.create_platform_fixture(); $$,
  '42501',
  'Platform administrator access required',
  'Ordinary users cannot create client workspaces'
);

-- 5: Unverified administrator.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.platform_unverified'),
  true
);

SELECT throws_ok(
  $$ SELECT pg_temp.create_platform_fixture(); $$,
  '42501',
  'A verified account email is required',
  'Administrator email must be verified'
);

-- 6: Verified administrator without current legal acceptance.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.platform_actor'),
  true
);

SELECT throws_ok(
  $$ SELECT pg_temp.create_platform_fixture(); $$,
  '42501',
  'Current legal acceptance is required',
  'Current legal acceptance is required before creation'
);

-- Accept the same current documents used by the other fixtures.
INSERT INTO private.account_legal_acceptances (
  user_id,
  terms_version,
  privacy_version,
  source
)
VALUES (
  current_setting('test.platform_actor')::uuid,
  '2026-11-03',
  '2026-11-03',
  'authenticated_acceptance'
);

-- 7–10: Validate creation details.
SELECT throws_ok(
  $$
    SELECT pg_temp.create_platform_fixture(
      p_slug => 'INVALID SLUG'
    );
  $$,
  '22023',
  'Invalid workspace URL name',
  'Invalid workspace URL is rejected'
);

SELECT throws_ok(
  $$
    SELECT pg_temp.create_platform_fixture(
      p_timezone => 'Invalid/Timezone'
    );
  $$,
  '22023',
  'Select a valid timezone',
  'Unknown timezone is rejected'
);

SELECT throws_ok(
  $$
    SELECT pg_temp.create_platform_fixture(
      p_email => 'invalid-email'
    );
  $$,
  '22023',
  'Enter a valid business email',
  'Invalid business email is rejected'
);

SELECT throws_ok(
  $$
    SELECT pg_temp.create_platform_fixture(
      p_request_id => NULL::uuid
    );
  $$,
  '22023',
  'A creation request ID is required',
  'Creation requires a retry identifier'
);

-- 11: Create despite an existing workspace membership.
SELECT lives_ok(
  $$ SELECT pg_temp.create_platform_fixture(); $$,
  'Administrator can prepare another workspace'
);

-- 12–17: Workspace, owner, subscription, and audit setup.
SELECT is(
  (
    SELECT name
    FROM public.organizations
    WHERE slug = 'prepared-' || current_setting('test.platform_actor')
  ),
  'Prepared Client',
  'Client workspace details are saved'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM public.organization_members AS member
    JOIN public.organizations AS organization
      ON organization.id = member.organization_id
    WHERE organization.slug =
      'prepared-' || current_setting('test.platform_actor')
      AND member.user_id =
        current_setting('test.platform_actor')::uuid
      AND member.role = 'owner'
      AND member.status = 'active'
  ),
  'Creating administrator receives active owner membership'
);

SELECT is(
  (
    SELECT subscription.plan_id
    FROM public.organization_subscriptions AS subscription
    JOIN public.organizations AS organization
      ON organization.id = subscription.organization_id
    WHERE organization.slug =
      'prepared-' || current_setting('test.platform_actor')
  ),
  'free',
  'New workspace starts on Free'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM public.organization_members
    WHERE organization_id =
      current_setting('test.platform_existing_org')::uuid
      AND user_id = current_setting('test.platform_actor')::uuid
      AND role = 'owner'
      AND status = 'active'
  ),
  'Existing workspace membership is preserved'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM public.platform_admin_audit_logs
    WHERE actor_user_id =
      current_setting('test.platform_actor')::uuid
      AND action = 'organization_created'
  ),
  1,
  'Workspace creation writes one audit entry'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM private.platform_workspace_creation_receipts
    WHERE actor_user_id =
      current_setting('test.platform_actor')::uuid
  ),
  1,
  'Workspace creation writes one retry receipt'
);

-- 18–20: Retry without duplicate creation or audit entries.
SELECT lives_ok(
  $$ SELECT pg_temp.create_platform_fixture(); $$,
  'Identical creation request can be retried'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM public.organizations
    WHERE slug = 'prepared-' || current_setting('test.platform_actor')
  ),
  1,
  'Retry does not create another workspace'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM public.platform_admin_audit_logs
    WHERE actor_user_id =
      current_setting('test.platform_actor')::uuid
      AND action = 'organization_created'
  ),
  1,
  'Retry does not duplicate the audit entry'
);

-- 21–23: Conflicts fail without recording successful creation.
SELECT throws_ok(
  $$
    SELECT pg_temp.create_platform_fixture(
      p_name => 'Changed Client Name'
    );
  $$,
  '22023',
  'Creation request ID was already used for different details',
  'Creation request ID cannot be reused for changed details'
);

SELECT throws_ok(
  $$
    SELECT pg_temp.create_platform_fixture(
      p_request_id => '00000000-0000-4000-8000-000000000002'
    );
  $$,
  '23505',
  'duplicate key value violates unique constraint "organizations_slug_key"',
  'Another creation request cannot claim the existing URL'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM private.platform_workspace_creation_receipts
    WHERE actor_user_id =
      current_setting('test.platform_actor')::uuid
  ),
  1,
  'Failed creation does not leave a success receipt'
);

-- 24: Ordinary users cannot use a known request ID.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.platform_user'),
  true
);

SELECT throws_ok(
  $$ SELECT pg_temp.create_platform_fixture(); $$,
  '42501',
  'Platform administrator access required',
  'Known creation request does not bypass administrator checks'
);

-- 25: Revoked administrators cannot replay old requests.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.platform_actor'),
  true
);

DELETE FROM public.platform_admins
WHERE user_id = current_setting('test.platform_actor')::uuid;

SELECT throws_ok(
  $$ SELECT pg_temp.create_platform_fixture(); $$,
  '42501',
  'Platform administrator access required',
  'Revoked administrator cannot replay a successful creation'
);

SELECT * FROM finish();

ROLLBACK;