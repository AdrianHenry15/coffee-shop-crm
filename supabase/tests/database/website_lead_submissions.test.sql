BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(25);

-- Isolated fixtures. Everything rolls back after testing.
DO $$
DECLARE
  v_org_a uuid := gen_random_uuid();
  v_org_b uuid := gen_random_uuid();
  v_form_id uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.organizations (id, name, slug)
  VALUES
    (
      v_org_a,
      'Website Lead Test A',
      'website-lead-a-' || v_org_a::text
    ),
    (
      v_org_b,
      'Website Lead Test B',
      'website-lead-b-' || v_org_b::text
    );

  INSERT INTO public.organization_lead_forms (
    id, organization_id, enabled, title
  )
  VALUES (
    v_form_id,
    v_org_a,
    true,
    'Website inquiry'
  );

  INSERT INTO private.website_lead_connections (
    organization_id,
    form_id,
    name,
    api_key_hash,
    enabled
  )
  VALUES (
    v_org_a,
    v_form_id,
    'Test website',
    repeat('a', 64),
    true
  );

  PERFORM set_config('test.website_org_a', v_org_a::text, true);
  PERFORM set_config('test.website_org_b', v_org_b::text, true);
  PERFORM set_config('test.website_form_id', v_form_id::text, true);
END;
$$;

-- A short helper keeps the assertions readable.
CREATE FUNCTION pg_temp.submit_website_fixture(
  p_key text DEFAULT repeat('a', 64),
  p_id uuid DEFAULT '00000000-0000-4000-8000-000000000001',
  p_message text DEFAULT 'Equipment: Test mower'
)
RETURNS void
LANGUAGE sql
AS $$
  SELECT public.submit_website_lead(
    p_key,
    p_id,
    ' Website Visitor ',
    ' VISITOR@EXAMPLE.COM ',
    ' (407) 555-0100 ',
    p_message
  );
$$;

-- 1–3: Only trusted application servers can execute submission.
SELECT ok(
  NOT has_function_privilege(
    'anon',
    'public.submit_website_lead(text,uuid,text,text,text,text)',
    'EXECUTE'
  ),
  'Anonymous callers cannot execute website submission'
);

SELECT ok(
  NOT has_function_privilege(
    'authenticated',
    'public.submit_website_lead(text,uuid,text,text,text,text)',
    'EXECUTE'
  ),
  'Signed-in users cannot execute website submission directly'
);

SELECT ok(
  has_function_privilege(
    'service_role',
    'public.submit_website_lead(text,uuid,text,text,text,text)',
    'EXECUTE'
  ),
  'Application service role can execute website submission'
);

-- 4–5: Invalid credentials and missing IDs.
SELECT throws_ok(
  $$ SELECT pg_temp.submit_website_fixture(repeat('b', 64)); $$,
  '42501',
  'Website lead connection is unavailable',
  'Unknown credential is rejected'
);

SELECT throws_ok(
  $$
    SELECT pg_temp.submit_website_fixture(
      p_id => NULL::uuid
    );
  $$,
  '22023',
  'Invalid submission',
  'A submission ID is required'
);

-- 6–10: Save into the connection's workspace.
SELECT lives_ok(
  $$ SELECT pg_temp.submit_website_fixture(); $$,
  'Valid website inquiry is saved'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM public.leads
    WHERE organization_id =
      current_setting('test.website_org_a')::uuid
  ),
  1,
  'Inquiry belongs to the authorized workspace'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM public.leads
    WHERE organization_id =
      current_setting('test.website_org_b')::uuid
  ),
  0,
  'Another workspace receives no lead'
);

SELECT is(
  (
    SELECT source
    FROM public.leads
    WHERE organization_id =
      current_setting('test.website_org_a')::uuid
  ),
  'website_form',
  'Inquiry receives the website source badge'
);

SELECT is(
  (
    SELECT email
    FROM public.leads
    WHERE organization_id =
      current_setting('test.website_org_a')::uuid
  ),
  'visitor@example.com',
  'Contact email is trimmed and normalized'
);

-- 11–13: Safe retries and conflicting payloads.
SELECT lives_ok(
  $$ SELECT pg_temp.submit_website_fixture(); $$,
  'Identical submission can be retried'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM public.leads
    WHERE organization_id =
      current_setting('test.website_org_a')::uuid
  ),
  1,
  'Retry does not create a duplicate lead'
);

SELECT throws_ok(
  $$
    SELECT pg_temp.submit_website_fixture(
      p_message => 'A different request'
    );
  $$,
  '22023',
  'Submission ID was already used for another message',
  'Submission ID cannot be reused for different content'
);

-- 14–16: Preserve long parts requests without truncation.
SELECT lives_ok(
  $$
    SELECT pg_temp.submit_website_fixture(
      p_id => '00000000-0000-4000-8000-000000000002',
      p_message => repeat('x', 12000)
    );
  $$,
  'A long website inquiry is accepted'
);

SELECT is(
  (
    SELECT notes
    FROM public.leads
    WHERE organization_id =
      current_setting('test.website_org_a')::uuid
      AND length(notes) = 12000
  ),
  repeat('x', 12000),
  'All long-message content is preserved'
);

SELECT throws_ok(
  $$
    SELECT pg_temp.submit_website_fixture(
      p_id => '00000000-0000-4000-8000-000000000003',
      p_message => repeat('x', 16001)
    );
  $$,
  '22023',
  'Enter a message containing 1–16,000 characters',
  'Oversized inquiry is rejected'
);

-- 17: Disabling a connection stops submissions.
UPDATE private.website_lead_connections
SET enabled = false
WHERE form_id = current_setting('test.website_form_id')::uuid;

SELECT throws_ok(
  $$ SELECT pg_temp.submit_website_fixture(); $$,
  '42501',
  'Website lead connection is unavailable',
  'Disabled connection cannot submit or replay requests'
);

UPDATE private.website_lead_connections
SET enabled = true
WHERE form_id = current_setting('test.website_form_id')::uuid;

-- 18: The workspace form is also an off switch.
UPDATE public.organization_lead_forms
SET enabled = false
WHERE id = current_setting('test.website_form_id')::uuid;

SELECT throws_ok(
  $$ SELECT pg_temp.submit_website_fixture(); $$,
  '42501',
  'Website lead connection is unavailable',
  'Disabled workspace form stops website submissions'
);

UPDATE public.organization_lead_forms
SET enabled = true
WHERE id = current_setting('test.website_form_id')::uuid;

-- 19–21: Rotation revokes the old key without losing retry receipts.
UPDATE private.website_lead_connections
SET api_key_hash = repeat('c', 64)
WHERE form_id = current_setting('test.website_form_id')::uuid;

SELECT throws_ok(
  $$ SELECT pg_temp.submit_website_fixture(); $$,
  '42501',
  'Website lead connection is unavailable',
  'Rotated credential no longer works'
);

SELECT lives_ok(
  $$ SELECT pg_temp.submit_website_fixture(repeat('c', 64)); $$,
  'Replacement credential can retry an existing submission'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM public.leads
    WHERE organization_id =
      current_setting('test.website_org_a')::uuid
  ),
  2,
  'Credential rotation does not duplicate saved inquiries'
);

-- Add receipts to reach the shared hourly submission limit.
INSERT INTO private.public_lead_submission_receipts (
  form_id,
  submission_id,
  payload_hash,
  created_at
)
SELECT
  current_setting('test.website_form_id')::uuid,
  gen_random_uuid(),
  md5('rate-fixture-' || entry::text),
  clock_timestamp()
FROM generate_series(1, 18) AS entry;

-- 22–25: Enforce limits while allowing successful retries.
SELECT throws_ok(
  $$
    SELECT pg_temp.submit_website_fixture(
      p_key => repeat('c', 64),
      p_id => '00000000-0000-4000-8000-000000000004'
    );
  $$,
  'P0001',
  'Contact form submission limit reached',
  'New inquiry is rejected at the hourly limit'
);

SELECT lives_ok(
  $$ SELECT pg_temp.submit_website_fixture(repeat('c', 64)); $$,
  'Previously successful inquiry can retry at the limit'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM private.public_lead_submission_receipts
    WHERE form_id = current_setting('test.website_form_id')::uuid
  ),
  20,
  'Rejected submissions and retries create no extra receipts'
);

SELECT is(
  (
    SELECT count(*)::integer
    FROM public.leads
    WHERE organization_id =
      current_setting('test.website_org_a')::uuid
  ),
  2,
  'Rejected submissions and retries create no extra leads'
);

SELECT * FROM finish();

ROLLBACK;