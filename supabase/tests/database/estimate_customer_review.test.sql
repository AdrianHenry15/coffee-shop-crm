BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT no_plan();

RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '', true);
SELECT set_config('request.jwt.claims', '{}', true);

DO $$
DECLARE
  v_org uuid := gen_random_uuid();
  v_other_org uuid := gen_random_uuid();
  v_owner uuid := gen_random_uuid();
  v_admin uuid := gen_random_uuid();
  v_member uuid := gen_random_uuid();
  v_outsider uuid := gen_random_uuid();
  v_customer uuid := gen_random_uuid();
  v_estimate uuid;
  i integer;
BEGIN
  INSERT INTO auth.users (
    id, instance_id, aud, role, email,
    encrypted_password, email_confirmed_at,
    created_at, updated_at
  )
  SELECT
    id,
    '00000000-0000-0000-0000-000000000000'::uuid,
    'authenticated',
    'authenticated',
    id::text || '@test.local',
    '',
    now(),
    now(),
    now()
  FROM unnest(
    ARRAY[v_owner, v_admin, v_member, v_outsider]
  ) AS fixture(id);

  INSERT INTO private.account_legal_acceptances (
    user_id, terms_version, privacy_version, source
  )
  SELECT
    id, '2026-11-03', '2026-11-03', 'authenticated_acceptance'
  FROM unnest(
    ARRAY[v_owner, v_admin, v_member, v_outsider]
  ) AS fixture(id);

  INSERT INTO public.organizations (id, name, slug)
  VALUES
    (v_org, 'Review Test', 'review-test-' || v_org::text),
    (
      v_other_org,
      'Other Review Test',
      'review-test-' || v_other_org::text
    );

  UPDATE public.organization_subscriptions
  SET plan_id = 'pro', status = 'active'
  WHERE organization_id IN (v_org, v_other_org);

  INSERT INTO public.organization_members (
    organization_id, user_id, role, status
  )
  VALUES
    (v_org, v_owner, 'owner', 'active'),
    (v_org, v_admin, 'admin', 'active'),
    (v_org, v_member, 'member', 'active'),
    (v_other_org, v_outsider, 'owner', 'active');

  INSERT INTO public.customers (
    id, organization_id, name, email
  )
  VALUES (
    v_customer, v_org, 'Review Customer', 'customer@example.com'
  );

  FOR i IN 1..3 LOOP
    v_estimate := gen_random_uuid();

    INSERT INTO public.estimates (
      id, organization_id, customer_id, notes
    )
    VALUES (
      v_estimate, v_org, v_customer, 'Private staff notes'
    );

    INSERT INTO public.estimate_items (
      organization_id, estimate_id,
      description, quantity, unit_price_cents
    )
    VALUES (
      v_org, v_estimate, 'Review service', 2, 1500
    );

    PERFORM set_config(
      'test.review_estimate_' || i,
      v_estimate::text,
      true
    );
  END LOOP;

  PERFORM set_config('test.review_org', v_org::text, true);
  PERFORM set_config('test.review_owner', v_owner::text, true);
  PERFORM set_config('test.review_admin', v_admin::text, true);
  PERFORM set_config('test.review_member', v_member::text, true);
  PERFORM set_config('test.review_outsider', v_outsider::text, true);
END;
$$;

-- Browser roles cannot call customer-response RPCs directly.
SELECT ok(
  NOT has_function_privilege(
    'anon',
    'public.respond_to_estimate_review(text,text)',
    'EXECUTE'
  )
  AND NOT has_function_privilege(
    'authenticated',
    'public.respond_to_estimate_review(text,text)',
    'EXECUTE'
  ),
  'Customer responses require the server service role'
);

SELECT ok(
  NOT has_function_privilege(
    'anon',
    'public.get_estimate_customer_review(text)',
    'EXECUTE'
  )
  AND NOT has_function_privilege(
    'authenticated',
    'public.get_estimate_customer_review(text)',
    'EXECUTE'
  ),
  'Customer review reads require the server service role'
);

SET LOCAL ROLE authenticated;

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.review_member'),
  true
);

SELECT throws_ok(
  $$
    SELECT public.issue_estimate_review_link(
      current_setting('test.review_org')::uuid,
      current_setting('test.review_estimate_1')::uuid,
      repeat('a', 64)
    )
  $$,
  '42501',
  'Workspace management access required',
  'Regular members cannot issue review links'
);

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.review_outsider'),
  true
);

SELECT throws_ok(
  $$
    SELECT public.issue_estimate_review_link(
      current_setting('test.review_org')::uuid,
      current_setting('test.review_estimate_1')::uuid,
      repeat('a', 64)
    )
  $$,
  '42501',
  'Workspace management access required',
  'Another workspace owner cannot issue a review link'
);

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.review_owner'),
  true
);

SELECT is(
  public.issue_estimate_review_link(
    current_setting('test.review_org')::uuid,
    current_setting('test.review_estimate_1')::uuid,
    repeat('a', 64)
  ),
  'customer@example.com',
  'Owner can issue a link to the customer email'
);

SELECT is(
  (
    SELECT status
    FROM public.estimates
    WHERE id = current_setting('test.review_estimate_1')::uuid
  ),
  'sent',
  'Issuing a review link moves the draft to Sent'
);

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.review_admin'),
  true
);

SELECT is(
  public.issue_estimate_review_link(
    current_setting('test.review_org')::uuid,
    current_setting('test.review_estimate_2')::uuid,
    repeat('b', 64)
  ),
  'customer@example.com',
  'Admin can issue a review link'
);

SELECT is(
  public.issue_estimate_review_link(
    current_setting('test.review_org')::uuid,
    current_setting('test.review_estimate_3')::uuid,
    repeat('c', 64)
  ),
  'customer@example.com',
  'A separate estimate can receive its own link'
);

-- Customer endpoints run as service_role without a signed-in user.
RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '', true);
SET LOCAL ROLE service_role;

SELECT is(
  (
    SELECT count(*)
    FROM public.get_estimate_customer_review(repeat('a', 64))
  ),
  1::bigint,
  'An active token opens one customer review'
);

SELECT is(
  (
    SELECT items
    FROM public.get_estimate_customer_review(repeat('a', 64))
  ),
  '[{
    "description": "Review service",
    "quantity": 2,
    "unit_price_cents": 1500
  }]'::jsonb,
  'Customer review returns the expected line item'
);

SELECT is(
  public.respond_to_estimate_review(repeat('a', 64), 'accepted'),
  'accepted',
  'Customer can accept the estimate'
);

SELECT is(
  public.respond_to_estimate_review(repeat('a', 64), 'accepted'),
  'accepted',
  'Repeating the same acceptance succeeds'
);

SELECT throws_ok(
  $$
    SELECT public.respond_to_estimate_review(
      repeat('a', 64), 'declined'
    )
  $$,
  '23514',
  'This estimate already has a final status',
  'A final acceptance cannot be changed to a decline'
);

SELECT is(
  public.respond_to_estimate_review(repeat('b', 64), 'declined'),
  'declined',
  'Customer can decline a separate estimate'
);

RESET ROLE;

SELECT is(
  (
    SELECT status
    FROM public.estimates
    WHERE id = current_setting('test.review_estimate_1')::uuid
  ),
  'accepted',
  'Acceptance updates the CRM estimate'
);

SELECT is(
  (
    SELECT status
    FROM public.estimates
    WHERE id = current_setting('test.review_estimate_2')::uuid
  ),
  'declined',
  'Decline updates the CRM estimate'
);

SET LOCAL ROLE authenticated;
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.review_owner'),
  true
);

SELECT is(
  (
    SELECT response
    FROM public.get_estimate_review_response(
      current_setting('test.review_org')::uuid,
      current_setting('test.review_estimate_1')::uuid
    )
  ),
  'accepted',
  'Owner can read the recorded customer response'
);

SELECT ok(
  (
    SELECT responded_at IS NOT NULL
    FROM public.get_estimate_review_response(
      current_setting('test.review_org')::uuid,
      current_setting('test.review_estimate_1')::uuid
    )
  ),
  'Customer response has a recorded timestamp'
);

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.review_outsider'),
  true
);

SELECT is(
  (
    SELECT count(*)
    FROM public.get_estimate_review_response(
      current_setting('test.review_org')::uuid,
      current_setting('test.review_estimate_1')::uuid
    )
  ),
  0::bigint,
  'Another workspace owner cannot read the response'
);

SELECT throws_ok(
  $$
    SELECT public.revoke_estimate_review_link(
      current_setting('test.review_org')::uuid,
      current_setting('test.review_estimate_3')::uuid
    )
  $$,
  '42501',
  'Workspace management access required',
  'Another workspace owner cannot revoke a link'
);

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.review_owner'),
  true
);

SELECT is(
  public.issue_estimate_review_link(
    current_setting('test.review_org')::uuid,
    current_setting('test.review_estimate_3')::uuid,
    repeat('d', 64)
  ),
  'customer@example.com',
  'Owner can replace an unanswered review link'
);

RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '', true);
SET LOCAL ROLE service_role;

SELECT is(
  (
    SELECT count(*)
    FROM public.get_estimate_customer_review(repeat('c', 64))
  ),
  0::bigint,
  'Replacing a link closes the old review'
);

SELECT throws_ok(
  $$
    SELECT public.respond_to_estimate_review(
      repeat('c', 64), 'accepted'
    )
  $$,
  'P0002',
  'Estimate review link is unavailable',
  'A replaced token cannot submit a response'
);

SELECT is(
  (
    SELECT count(*)
    FROM public.get_estimate_customer_review(repeat('d', 64))
  ),
  1::bigint,
  'The replacement token opens the review'
);

-- Expire the fixture without waiting seven days.
RESET ROLE;

UPDATE private.estimate_review_links
SET expires_at = clock_timestamp() - interval '1 second'
WHERE estimate_id = current_setting('test.review_estimate_3')::uuid;

SET LOCAL ROLE service_role;

SELECT is(
  (
    SELECT count(*)
    FROM public.get_estimate_customer_review(repeat('d', 64))
  ),
  0::bigint,
  'Expired links cannot open a review'
);

SELECT throws_ok(
  $$
    SELECT public.respond_to_estimate_review(
      repeat('d', 64), 'accepted'
    )
  $$,
  'P0002',
  'Estimate review link is unavailable',
  'Expired links cannot submit a response'
);

RESET ROLE;
SET LOCAL ROLE authenticated;

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.review_owner'),
  true
);

SELECT is(
  public.issue_estimate_review_link(
    current_setting('test.review_org')::uuid,
    current_setting('test.review_estimate_3')::uuid,
    repeat('e', 64)
  ),
  'customer@example.com',
  'Owner can replace an expired link'
);

SELECT is(
  public.revoke_estimate_review_link(
    current_setting('test.review_org')::uuid,
    current_setting('test.review_estimate_3')::uuid
  ),
  true,
  'Owner can revoke an active unanswered link'
);

SELECT is(
  public.revoke_estimate_review_link(
    current_setting('test.review_org')::uuid,
    current_setting('test.review_estimate_3')::uuid
  ),
  false,
  'Repeated revocation reports no active link'
);

RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '', true);
SET LOCAL ROLE service_role;

SELECT is(
  (
    SELECT count(*)
    FROM public.get_estimate_customer_review(repeat('e', 64))
  ),
  0::bigint,
  'Revoked links cannot open a review'
);

SELECT throws_ok(
  $$
    SELECT public.respond_to_estimate_review(
      repeat('e', 64), 'accepted'
    )
  $$,
  'P0002',
  'Estimate review link is unavailable',
  'Revoked links cannot submit a response'
);

RESET ROLE;

SELECT is(
  (
    SELECT status
    FROM public.estimates
    WHERE id = current_setting('test.review_estimate_3')::uuid
  ),
  'sent',
  'Rejected responses leave the estimate awaiting a response'
);

SELECT * FROM finish();
ROLLBACK;