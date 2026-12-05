-- Extend the existing administrative audit actions.
ALTER TABLE public.platform_admin_audit_logs
  DROP CONSTRAINT platform_admin_audit_logs_action_check;

ALTER TABLE public.platform_admin_audit_logs
  ADD CONSTRAINT platform_admin_audit_logs_action_check
  CHECK (
    action IN (
      'partner_granted',
      'partner_revoked',
      'maintenance_updated',
      'organization_created'
    )
  );


-- Prevent duplicate workspaces when a creation response is retried.
CREATE TABLE private.platform_workspace_creation_receipts (
  actor_user_id uuid NOT NULL
    REFERENCES auth.users(id) ON DELETE CASCADE,
  request_id uuid NOT NULL,
  organization_id uuid NOT NULL
    REFERENCES public.organizations(id) ON DELETE CASCADE,
  payload_hash text NOT NULL CHECK (length(payload_hash) = 32),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (actor_user_id, request_id)
);

ALTER TABLE private.platform_workspace_creation_receipts
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE private.platform_workspace_creation_receipts
FROM PUBLIC, anon, authenticated, service_role;


CREATE FUNCTION public.create_platform_workspace(
  p_request_id uuid,
  p_name text,
  p_slug text,
  p_email text,
  p_timezone text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_confirmed_at timestamptz;
  v_name text := btrim(p_name);
  v_email text := lower(btrim(p_email));
  v_timezone text := btrim(p_timezone);
  v_org_id uuid;
  v_payload_hash text;
  v_existing_hash text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  IF NOT private.is_platform_admin() THEN
    RAISE EXCEPTION 'Platform administrator access required'
      USING ERRCODE = '42501';
  END IF;

  -- Serialize this account's creation requests.
  SELECT account.email_confirmed_at
  INTO v_confirmed_at
  FROM auth.users AS account
  WHERE account.id = v_user_id
  FOR UPDATE;

  IF NOT FOUND OR v_confirmed_at IS NULL THEN
    RAISE EXCEPTION 'A verified account email is required'
      USING ERRCODE = '42501';
  END IF;

  -- Recheck and hold administrator access for this transaction.
  -- Administrator revocation locks this same row.
  PERFORM 1
  FROM public.platform_admins AS administrator
  WHERE administrator.user_id = v_user_id
    AND administrator.role IN ('owner', 'admin')
  FOR SHARE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Platform administrator access required'
      USING ERRCODE = '42501';
  END IF;

  IF NOT public.has_current_legal_acceptance() THEN
    RAISE EXCEPTION 'Current legal acceptance is required'
      USING ERRCODE = '42501';
  END IF;

  IF p_request_id IS NULL THEN
    RAISE EXCEPTION 'A creation request ID is required'
      USING ERRCODE = '22023';
  END IF;

  IF v_name IS NULL
    OR length(v_name) NOT BETWEEN 1 AND 100
  THEN
    RAISE EXCEPTION 'Business name must contain 1–100 characters'
      USING ERRCODE = '22023';
  END IF;

  IF p_slug IS NULL
    OR length(p_slug) NOT BETWEEN 1 AND 60
    OR p_slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$'
  THEN
    RAISE EXCEPTION 'Invalid workspace URL name'
      USING ERRCODE = '22023';
  END IF;

  IF v_email IS NULL
    OR length(v_email) > 254
    OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
  THEN
    RAISE EXCEPTION 'Enter a valid business email'
      USING ERRCODE = '22023';
  END IF;

  IF v_timezone IS NULL
    OR length(v_timezone) > 100
    OR NOT EXISTS (
      SELECT 1
      FROM pg_catalog.pg_timezone_names AS timezone
      WHERE timezone.name = v_timezone
    )
  THEN
    RAISE EXCEPTION 'Select a valid timezone'
      USING ERRCODE = '22023';
  END IF;

  v_payload_hash := md5(
    jsonb_build_object(
      'name', v_name,
      'slug', p_slug,
      'email', v_email,
      'timezone', v_timezone
    )::text
  );

  SELECT
    receipt.organization_id,
    receipt.payload_hash
  INTO v_org_id, v_existing_hash
  FROM private.platform_workspace_creation_receipts AS receipt
  WHERE receipt.actor_user_id = v_user_id
    AND receipt.request_id = p_request_id;

  IF FOUND THEN
    IF v_existing_hash IS DISTINCT FROM v_payload_hash THEN
      RAISE EXCEPTION 'Creation request ID was already used for different details'
        USING ERRCODE = '22023';
    END IF;

    RETURN v_org_id;
  END IF;

  -- Reuse organization creation and its active owner membership.
  -- Existing organization triggers initialize subscription settings.
  v_org_id := public.create_organization(v_name, p_slug);

  UPDATE public.organizations
  SET
    email = v_email,
    timezone = v_timezone,
    updated_at = now()
  WHERE id = v_org_id;

  INSERT INTO public.platform_admin_audit_logs (
    actor_user_id,
    organization_id,
    action,
    previous_values,
    new_values
  )
  VALUES (
    v_user_id,
    v_org_id,
    'organization_created',
    NULL,
    jsonb_build_object(
      'name', v_name,
      'slug', p_slug,
      'email', v_email,
      'timezone', v_timezone,
      'initial_owner_user_id', v_user_id
    )
  );

  INSERT INTO private.platform_workspace_creation_receipts (
    actor_user_id,
    request_id,
    organization_id,
    payload_hash
  )
  VALUES (
    v_user_id,
    p_request_id,
    v_org_id,
    v_payload_hash
  );

  RETURN v_org_id;
END;
$$;

REVOKE ALL ON FUNCTION public.create_platform_workspace(
  uuid, text, text, text, text
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.create_platform_workspace(
  uuid, text, text, text, text
)
TO authenticated;