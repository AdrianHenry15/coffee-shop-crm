BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(33);

-- =========================================================
-- Synthetic users
-- =========================================================

INSERT INTO auth.users (
    id,
    email,
    email_confirmed_at,
    raw_user_meta_data
)
SELECT
    id,
    email,
    now(),
    CASE
        WHEN accepted THEN jsonb_build_object(
            'legal_accepted', true,
            'terms_version', '2026-11-03',
            'privacy_version', '2026-11-03'
        )
        ELSE '{}'::jsonb
    END
FROM (
    VALUES
        (
            'fb000000-0000-4000-8000-000000000001'::uuid,
            'feedback-member@example.test',
            true
        ),
        (
            'fb000000-0000-4000-8000-000000000002'::uuid,
            'feedback-owner@example.test',
            true
        ),
        (
            'fb000000-0000-4000-8000-000000000003'::uuid,
            'feedback-admin@example.test',
            true
        ),
        (
            'fb000000-0000-4000-8000-000000000004'::uuid,
            'feedback-support@example.test',
            true
        ),
        (
            'fb000000-0000-4000-8000-000000000005'::uuid,
            'feedback-unaccepted@example.test',
            false
        )
) AS fixtures(id, email, accepted);


-- =========================================================
-- Synthetic organizations
-- =========================================================

INSERT INTO public.organizations (
    id,
    name,
    slug
)
VALUES
    (
        'fb100000-0000-4000-8000-000000000001',
        'Feedback Test A',
        'feedback-test-a'
    ),
    (
        'fb100000-0000-4000-8000-000000000002',
        'Feedback Test B',
        'feedback-test-b'
    );

    -- =========================================================
-- Synthetic subscription capacity
-- =========================================================

UPDATE public.organization_subscriptions
SET
    plan_id = 'pro',
    status = 'active'
WHERE organization_id IN (
    'fb100000-0000-4000-8000-000000000001',
    'fb100000-0000-4000-8000-000000000002'
);


-- =========================================================
-- Organization memberships
-- =========================================================

INSERT INTO public.organization_members (
    organization_id,
    user_id,
    role,
    status
)
VALUES
    (
        'fb100000-0000-4000-8000-000000000001',
        'fb000000-0000-4000-8000-000000000001',
        'member',
        'active'
    ),
    (
        'fb100000-0000-4000-8000-000000000001',
        'fb000000-0000-4000-8000-000000000002',
        'owner',
        'active'
    ),
    (
        'fb100000-0000-4000-8000-000000000001',
        'fb000000-0000-4000-8000-000000000005',
        'member',
        'active'
    );


-- =========================================================
-- Platform permissions
-- =========================================================

INSERT INTO public.platform_admins (
    user_id,
    role
)
VALUES
    (
        'fb000000-0000-4000-8000-000000000003',
        'admin'
    ),
    (
        'fb000000-0000-4000-8000-000000000004',
        'support'
    );


-- =========================================================
-- Active member
-- =========================================================

SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claims', '{}', true);

SELECT set_config(
    'request.jwt.claim.sub',
    'fb000000-0000-4000-8000-000000000001',
    true
);

-- 1. Legal acceptance fixture

SELECT is(
    public.has_current_legal_acceptance(),
    true,
    'Member has accepted current legal documents'
);

-- 2. Submit feedback

SELECT lives_ok(
    $$
        INSERT INTO public.product_feedback (
            organization_id,
            submitted_by,
            category,
            title,
            description
        )
        VALUES (
            'fb100000-0000-4000-8000-000000000001',
            'fb000000-0000-4000-8000-000000000001',
            'feature_request',
            'Bulk catalog editing',
            'Allow editing multiple products.'
        )
    $$,
    'Active member can submit feedback'
);

-- 3. Read own feedback

SELECT is(
    (
        SELECT count(*)::integer
        FROM public.product_feedback
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
    ),
    1,
    'Member can read their own feedback'
);

-- 4. Cannot impersonate another user

SELECT throws_ok(
    $$
        INSERT INTO public.product_feedback (
            organization_id,
            submitted_by,
            category,
            title,
            description
        )
        VALUES (
            'fb100000-0000-4000-8000-000000000001',
            'fb000000-0000-4000-8000-000000000002',
            'general',
            'Invalid submitter',
            'Impersonation attempt'
        )
    $$,
    '42501',
    NULL,
    'Member cannot submit as another user'
);

-- 5. Cross-tenant submission

SELECT throws_ok(
    $$
        INSERT INTO public.product_feedback (
            organization_id,
            submitted_by,
            category,
            title,
            description
        )
        VALUES (
            'fb100000-0000-4000-8000-000000000002',
            'fb000000-0000-4000-8000-000000000001',
            'general',
            'Invalid workspace',
            'Cross-tenant attempt'
        )
    $$,
    '42501',
    NULL,
    'Member cannot submit to another workspace'
);

-- 6. Cannot choose initial priority

SELECT throws_ok(
    $$
        INSERT INTO public.product_feedback (
            organization_id,
            submitted_by,
            category,
            title,
            description,
            priority
        )
        VALUES (
            'fb100000-0000-4000-8000-000000000001',
            'fb000000-0000-4000-8000-000000000001',
            'general',
            'Priority override',
            'Unauthorized priority',
            'urgent'
        )
    $$,
    '42501',
    NULL,
    'Member cannot assign submission priority'
);

-- 7. Cannot modify status

SELECT results_eq(
    $$
        UPDATE public.product_feedback
        SET status = 'resolved'
        WHERE title = 'Bulk catalog editing'
        RETURNING id
    $$,
    $$
        SELECT NULL::uuid WHERE false
    $$,
    'Member cannot change feedback status'
);

-- 8. Cannot edit original description

SELECT throws_ok(
    $$
        UPDATE public.product_feedback
        SET description = 'Modified description'
        WHERE title = 'Bulk catalog editing'
    $$,
    '42501',
    NULL,
    'Member cannot modify original feedback'
);

-- 9. Invalid category

SELECT throws_ok(
    $$
        INSERT INTO public.product_feedback (
            organization_id,
            submitted_by,
            category,
            title,
            description
        )
        VALUES (
            'fb100000-0000-4000-8000-000000000001',
            'fb000000-0000-4000-8000-000000000001',
            'invalid',
            'Invalid category',
            'Test description'
        )
    $$,
    '23514',
    NULL,
    'Invalid feedback categories are rejected'
);

-- 10. Excessive title length

SELECT throws_ok(
    $$
        INSERT INTO public.product_feedback (
            organization_id,
            submitted_by,
            category,
            title,
            description
        )
        VALUES (
            'fb100000-0000-4000-8000-000000000001',
            'fb000000-0000-4000-8000-000000000001',
            'general',
            repeat('x', 151),
            'Test description'
        )
    $$,
    '23514',
    NULL,
    'Excessive title length is rejected'
);


-- =========================================================
-- Workspace owner
-- =========================================================

SELECT set_config(
    'request.jwt.claim.sub',
    'fb000000-0000-4000-8000-000000000002',
    true
);

-- 11. Feedback remains private from workspace owners

SELECT is(
    (
        SELECT count(*)::integer
        FROM public.product_feedback
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
    ),
    0,
    'Workspace owner cannot read another member feedback'
);


-- =========================================================
-- Platform support
-- =========================================================

SELECT set_config(
    'request.jwt.claim.sub',
    'fb000000-0000-4000-8000-000000000004',
    true
);

-- 12. Support cannot read private feedback

SELECT is(
    (
        SELECT count(*)::integer
        FROM public.product_feedback
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
    ),
    0,
    'Platform support cannot read feedback'
);


-- =========================================================
-- User without legal acceptance
-- =========================================================

SELECT set_config(
    'request.jwt.claim.sub',
    'fb000000-0000-4000-8000-000000000005',
    true
);

-- 13. Cannot submit before accepting legal documents

SELECT throws_ok(
    $$
        INSERT INTO public.product_feedback (
            organization_id,
            submitted_by,
            category,
            title,
            description
        )
        VALUES (
            'fb100000-0000-4000-8000-000000000001',
            'fb000000-0000-4000-8000-000000000005',
            'general',
            'Unaccepted user',
            'Test description'
        )
    $$,
    '42501',
    NULL,
    'Legal acceptance is required to submit feedback'
);


-- =========================================================
-- Platform administrator
-- =========================================================

SELECT set_config(
    'request.jwt.claim.sub',
    'fb000000-0000-4000-8000-000000000003',
    true
);

-- 14. Administrator can read feedback

SELECT is(
    (
        SELECT count(*)::integer
        FROM public.product_feedback
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
    ),
    1,
    'Platform administrator can read feedback'
);

-- 15. Administrator can resolve feedback

SELECT lives_ok(
    $$
        UPDATE public.product_feedback
        SET
            status = 'resolved',
            priority = 'high'
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
    $$,
    'Platform administrator can resolve feedback'
);

-- 16. Status persisted

SELECT is(
    (
        SELECT status
        FROM public.product_feedback
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
    ),
    'resolved'::text,
    'Resolved status is persisted'
);

-- 17. Resolution timestamp recorded

SELECT ok(
    (
        SELECT resolved_at IS NOT NULL
        FROM public.product_feedback
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
    ),
    'Resolution timestamp is automatically recorded'
);

-- 18. Administrator can reopen feedback

SELECT lives_ok(
    $$
        UPDATE public.product_feedback
        SET status = 'under_review'
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
    $$,
    'Administrator can reopen feedback'
);

-- 19. Reopening clears resolution timestamp

SELECT ok(
    (
        SELECT resolved_at IS NULL
        FROM public.product_feedback
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
    ),
    'Reopened feedback clears resolution timestamp'
);


-- =========================================================
-- Anonymous access
-- =========================================================

RESET ROLE;
SET LOCAL ROLE anon;

SELECT set_config('request.jwt.claims', '{}', true);
SELECT set_config('request.jwt.claim.sub', '', true);

-- 20. Anonymous feedback read

SELECT throws_ok(
    $$
        SELECT * FROM public.product_feedback
    $$,
    '42501',
    NULL,
    'Anonymous users cannot read feedback'
);

-- 21. Anonymous feedback submission

SELECT throws_ok(
    $$
        INSERT INTO public.product_feedback (
            organization_id,
            submitted_by,
            category,
            title,
            description
        )
        VALUES (
            'fb100000-0000-4000-8000-000000000001',
            'fb000000-0000-4000-8000-000000000001',
            'general',
            'Anonymous submission',
            'Unauthorized submission'
        )
    $$,
    '42501',
    NULL,
    'Anonymous users cannot submit feedback'
);


-- =========================================================
-- Additional member restrictions
-- =========================================================

RESET ROLE;
SET LOCAL ROLE authenticated;

SELECT set_config(
    'request.jwt.claim.sub',
    'fb000000-0000-4000-8000-000000000001',
    true
);

-- 22. Cannot delete feedback

SELECT throws_ok(
    $$
        DELETE FROM public.product_feedback
        WHERE title = 'Bulk catalog editing'
    $$,
    '42501',
    NULL,
    'Member cannot delete feedback'
);

-- 23. Cannot assign initial status

SELECT throws_ok(
    $$
        INSERT INTO public.product_feedback (
            organization_id,
            submitted_by,
            category,
            title,
            description,
            status
        )
        VALUES (
            'fb100000-0000-4000-8000-000000000001',
            'fb000000-0000-4000-8000-000000000001',
            'general',
            'Status override',
            'Unauthorized status',
            'planned'
        )
    $$,
    '42501',
    NULL,
    'Member cannot assign initial feedback status'
);

-- 24. Cannot forge resolution metadata

SELECT throws_ok(
    $$
        INSERT INTO public.product_feedback (
            organization_id,
            submitted_by,
            category,
            title,
            description,
            resolved_at
        )
        VALUES (
            'fb100000-0000-4000-8000-000000000001',
            'fb000000-0000-4000-8000-000000000001',
            'general',
            'Timestamp override',
            'Unauthorized resolution metadata',
            now()
        )
    $$,
    '42501',
    NULL,
    'Member cannot forge resolution timestamp'
);

-- 25. Whitespace-only title

SELECT throws_ok(
    $$
        INSERT INTO public.product_feedback (
            organization_id,
            submitted_by,
            category,
            title,
            description
        )
        VALUES (
            'fb100000-0000-4000-8000-000000000001',
            'fb000000-0000-4000-8000-000000000001',
            'general',
            '   ',
            'Test description'
        )
    $$,
    '23514',
    NULL,
    'Whitespace-only feedback title is rejected'
);

-- 26. Excessive description length

SELECT throws_ok(
    $$
        INSERT INTO public.product_feedback (
            organization_id,
            submitted_by,
            category,
            title,
            description
        )
        VALUES (
            'fb100000-0000-4000-8000-000000000001',
            'fb000000-0000-4000-8000-000000000001',
            'general',
            'Description length test',
            repeat('x', 5001)
        )
    $$,
    '23514',
    NULL,
    'Excessive feedback description length is rejected'
);


-- =========================================================
-- Platform support restrictions
-- =========================================================

SELECT set_config(
    'request.jwt.claim.sub',
    'fb000000-0000-4000-8000-000000000004',
    true
);

-- 27. Support cannot modify feedback

SELECT results_eq(
    $$
        UPDATE public.product_feedback
        SET status = 'resolved'
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
        RETURNING id
    $$,
    $$
        SELECT NULL::uuid WHERE false
    $$,
    'Platform support cannot update feedback'
);


-- =========================================================
-- Platform administrator restrictions
-- =========================================================

SELECT set_config(
    'request.jwt.claim.sub',
    'fb000000-0000-4000-8000-000000000003',
    true
);

-- 28. Administrator cannot modify original submission

SELECT throws_ok(
    $$
        UPDATE public.product_feedback
        SET description = 'Altered by administrator'
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
    $$,
    '42501',
    NULL,
    'Administrator cannot modify original feedback'
);

-- 29. Administrator cannot delete feedback

SELECT throws_ok(
    $$
        DELETE FROM public.product_feedback
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
    $$,
    '42501',
    NULL,
    'Administrator cannot delete feedback'
);


-- =========================================================
-- Administrator without legal acceptance
-- =========================================================

RESET ROLE;

INSERT INTO public.platform_admins (
    user_id,
    role
)
VALUES (
    'fb000000-0000-4000-8000-000000000005',
    'admin'
);

SET LOCAL ROLE authenticated;

SELECT set_config(
    'request.jwt.claim.sub',
    'fb000000-0000-4000-8000-000000000005',
    true
);

-- 30. Legal acceptance required for administrator reads

SELECT is(
    (
        SELECT count(*)::integer
        FROM public.product_feedback
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
    ),
    0,
    'Administrator without legal acceptance cannot read feedback'
);

-- 31. Legal acceptance required for administrator updates

SELECT results_eq(
    $$
        UPDATE public.product_feedback
        SET status = 'resolved'
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
        RETURNING id
    $$,
    $$
        SELECT NULL::uuid WHERE false
    $$,
    'Administrator without legal acceptance cannot update feedback'
);


-- =========================================================
-- Suspended organization member
-- =========================================================

RESET ROLE;

UPDATE public.organization_members
SET status = 'suspended'
WHERE organization_id =
    'fb100000-0000-4000-8000-000000000001'
AND user_id =
    'fb000000-0000-4000-8000-000000000001';

SET LOCAL ROLE authenticated;

SELECT set_config(
    'request.jwt.claim.sub',
    'fb000000-0000-4000-8000-000000000001',
    true
);

-- 32. Suspended member cannot read previous feedback

SELECT is(
    (
        SELECT count(*)::integer
        FROM public.product_feedback
        WHERE organization_id =
            'fb100000-0000-4000-8000-000000000001'
    ),
    0,
    'Suspended member cannot read previous feedback'
);

-- 33. Suspended member cannot submit feedback

SELECT throws_ok(
    $$
        INSERT INTO public.product_feedback (
            organization_id,
            submitted_by,
            category,
            title,
            description
        )
        VALUES (
            'fb100000-0000-4000-8000-000000000001',
            'fb000000-0000-4000-8000-000000000001',
            'general',
            'Suspended member submission',
            'Unauthorized submission'
        )
    $$,
    '42501',
    NULL,
    'Suspended member cannot submit feedback'
);


-- =========================================================
-- Complete test transaction
-- =========================================================

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
