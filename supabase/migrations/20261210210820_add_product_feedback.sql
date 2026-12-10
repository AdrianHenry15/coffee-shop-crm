
-- =========================================================
-- CoffeeShopCRM Product Feedback
-- =========================================================

CREATE TABLE public.product_feedback (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    organization_id uuid NOT NULL
        REFERENCES public.organizations(id)
        ON DELETE CASCADE,

    submitted_by uuid NOT NULL
        REFERENCES auth.users(id)
        ON DELETE CASCADE,

    category text NOT NULL,

    title text NOT NULL,

    description text NOT NULL,

    status text NOT NULL DEFAULT 'submitted',

    priority text NOT NULL DEFAULT 'normal',

    created_at timestamptz NOT NULL DEFAULT now(),

    updated_at timestamptz NOT NULL DEFAULT now(),

    resolved_at timestamptz,

    CONSTRAINT product_feedback_category_check
        CHECK (
            category IN (
                'bug_report',
                'feature_request',
                'improvement',
                'general'
            )
        ),

    CONSTRAINT product_feedback_status_check
        CHECK (
            status IN (
                'submitted',
                'under_review',
                'planned',
                'in_progress',
                'resolved',
                'closed'
            )
        ),

    CONSTRAINT product_feedback_priority_check
        CHECK (
            priority IN (
                'low',
                'normal',
                'high',
                'urgent'
            )
        ),

    CONSTRAINT product_feedback_title_length_check
        CHECK (
            char_length(title) BETWEEN 1 AND 150
            AND btrim(title) <> ''
        ),

    CONSTRAINT product_feedback_description_length_check
        CHECK (
            char_length(description) BETWEEN 1 AND 5000
            AND btrim(description) <> ''
        ),

    CONSTRAINT product_feedback_resolution_check
        CHECK (
            (status = 'resolved' AND resolved_at IS NOT NULL)
            OR
            (status <> 'resolved' AND resolved_at IS NULL)
        )
);


-- =========================================================
-- Indexes
-- =========================================================

CREATE INDEX product_feedback_submitter_idx
    ON public.product_feedback (
        submitted_by,
        organization_id,
        created_at DESC
    );

CREATE INDEX product_feedback_admin_queue_idx
    ON public.product_feedback (
        status,
        created_at DESC
    );

CREATE INDEX product_feedback_organization_idx
    ON public.product_feedback (organization_id);


-- =========================================================
-- Row-Level Security
-- =========================================================

ALTER TABLE public.product_feedback
    ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.product_feedback
    FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE public.product_feedback
    TO authenticated;

GRANT INSERT (
    organization_id,
    submitted_by,
    category,
    title,
    description
)
ON public.product_feedback
TO authenticated;

GRANT UPDATE (
    status,
    priority
)
ON public.product_feedback
TO authenticated;


-- =========================================================
-- Read Policies
-- =========================================================

CREATE POLICY "Members can read their own feedback"
ON public.product_feedback
FOR SELECT
TO authenticated
USING (
    submitted_by = (SELECT auth.uid())
    AND private.is_org_member(organization_id)
    AND (SELECT public.has_current_legal_acceptance())
);

CREATE POLICY "Platform admins can read feedback"
ON public.product_feedback
FOR SELECT
TO authenticated
USING (
    (SELECT private.is_platform_admin())
    AND (SELECT public.has_current_legal_acceptance())
);


-- =========================================================
-- Submission Policy
-- =========================================================

CREATE POLICY "Members can submit their own feedback"
ON public.product_feedback
FOR INSERT
TO authenticated
WITH CHECK (
    submitted_by = (SELECT auth.uid())
    AND private.is_org_member(organization_id)
    AND (SELECT public.has_current_legal_acceptance())
    AND status = 'submitted'
    AND priority = 'normal'
    AND resolved_at IS NULL
);


-- =========================================================
-- Administration Policy
-- =========================================================

CREATE POLICY "Platform admins can manage feedback"
ON public.product_feedback
FOR UPDATE
TO authenticated
USING (
    (SELECT private.is_platform_admin())
    AND (SELECT public.has_current_legal_acceptance())
)
WITH CHECK (
    (SELECT private.is_platform_admin())
    AND (SELECT public.has_current_legal_acceptance())
);


-- =========================================================
-- Timestamp Management
-- =========================================================

CREATE FUNCTION private.update_product_feedback_metadata()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    NEW.updated_at := now();

    IF NEW.status = 'resolved' THEN
        NEW.resolved_at :=
            COALESCE(OLD.resolved_at, now());
    ELSE
        NEW.resolved_at := NULL;
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION
    private.update_product_feedback_metadata()
FROM PUBLIC, anon, authenticated;

CREATE TRIGGER update_product_feedback_metadata
BEFORE UPDATE ON public.product_feedback
FOR EACH ROW
EXECUTE FUNCTION private.update_product_feedback_metadata();
