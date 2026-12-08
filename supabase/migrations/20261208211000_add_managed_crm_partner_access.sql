-- Managed CRM access is independent of Stripe and the legacy Partner bonuses.
CREATE TABLE private.crm_partner_entitlements (
  id uuid PRIMARY KEY,
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL,
  agreement_ref text NOT NULL,
  granted_at timestamptz NOT NULL,
  revoked_at timestamptz,
  CONSTRAINT crm_partner_entitlement_period CHECK (
    isfinite(starts_at) AND isfinite(ends_at) AND starts_at < ends_at
  ),
  CONSTRAINT crm_partner_agreement_reference CHECK (
    agreement_ref COLLATE "C" ~ '^[A-Za-z0-9][A-Za-z0-9._:/-]{0,99}$'
  )
);

ALTER TABLE private.crm_partner_entitlements ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE private.crm_partner_entitlements
FROM PUBLIC, anon, authenticated, service_role;

CREATE INDEX crm_partner_entitlements_active_org_idx
ON private.crm_partner_entitlements (organization_id, ends_at)
WHERE revoked_at IS NULL;

ALTER TABLE public.platform_admin_audit_logs
  DROP CONSTRAINT platform_admin_audit_logs_action_check,
  ADD CONSTRAINT platform_admin_audit_logs_action_check CHECK (
    action IN (
      'partner_granted', 'partner_revoked', 'maintenance_updated',
      'organization_created', 'crm_partner_granted', 'crm_partner_revoked'
    )
  );

CREATE FUNCTION private.has_crm_partner_access(org_uuid uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM private.crm_partner_entitlements AS entitlement
    WHERE entitlement.organization_id = org_uuid
      AND entitlement.revoked_at IS NULL
      AND entitlement.starts_at <= statement_timestamp()
      AND entitlement.ends_at > statement_timestamp()
  );
$$;

REVOKE ALL ON FUNCTION private.has_crm_partner_access(uuid)
FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.has_organization_crm_partner_access(org_uuid uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF (SELECT auth.uid()) IS NULL OR NOT private.is_org_member(org_uuid) THEN
    RAISE EXCEPTION 'Organization access denied' USING ERRCODE = '42501';
  END IF;

  RETURN private.has_crm_partner_access(org_uuid);
END;
$$;

REVOKE ALL ON FUNCTION public.has_organization_crm_partner_access(uuid)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.has_organization_crm_partner_access(uuid)
TO authenticated;

CREATE FUNCTION public.grant_crm_partner_access(
  org_uuid uuid,
  grant_uuid uuid,
  starts_at timestamptz,
  ends_at timestamptz,
  agreement_ref text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  actor_id uuid := auth.uid();
  existing_grant private.crm_partner_entitlements%ROWTYPE;
  inserted_grant private.crm_partner_entitlements%ROWTYPE;
  operation_at timestamptz;
BEGIN
  IF actor_id IS NULL OR NOT private.is_platform_admin() THEN
    RAISE EXCEPTION 'Platform administrator access required' USING ERRCODE = '42501';
  END IF;

  -- Recheck and hold platform authorization while the organization is changed.
  PERFORM 1
  FROM public.platform_admins AS administrator
  WHERE administrator.user_id = actor_id AND administrator.role IN ('owner', 'admin')
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Platform administrator access required' USING ERRCODE = '42501';
  END IF;

  IF grant_uuid IS NULL OR starts_at IS NULL OR ends_at IS NULL
    OR NOT isfinite(starts_at) OR NOT isfinite(ends_at) OR ends_at <= starts_at
    OR agreement_ref IS NULL
    OR agreement_ref COLLATE "C" !~ '^[A-Za-z0-9][A-Za-z0-9._:/-]{0,99}$'
  THEN
    RAISE EXCEPTION 'Invalid CRM Partner grant period or reference' USING ERRCODE = '22023';
  END IF;

  -- Match capacity enforcement's organization lock and serialize grants and revocations.
  PERFORM 1 FROM public.organizations WHERE id = org_uuid FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Organization not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT entitlement.* INTO existing_grant
  FROM private.crm_partner_entitlements AS entitlement
  WHERE entitlement.id = grant_uuid;

  IF FOUND THEN
    IF (existing_grant.organization_id, existing_grant.starts_at, existing_grant.ends_at, existing_grant.agreement_ref)
      IS DISTINCT FROM (org_uuid, starts_at, ends_at, agreement_ref)
    THEN
      RAISE EXCEPTION 'CRM Partner grant ID already used' USING ERRCODE = '22023';
    END IF;

    -- The same operation stays idempotent after the grant ends or is revoked.
    RETURN;
  END IF;

  operation_at := clock_timestamp();
  IF ends_at <= operation_at THEN
    RAISE EXCEPTION 'CRM Partner grant must end in the future' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.stripe_checkout_reservations AS reservation
    WHERE reservation.organization_id = org_uuid AND reservation.status = 'pending'
  ) THEN
    RAISE EXCEPTION 'Reconcile the pending Stripe checkout before granting CRM Partner access'
      USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM private.crm_partner_entitlements AS entitlement
    WHERE entitlement.organization_id = org_uuid
      AND entitlement.revoked_at IS NULL
      AND entitlement.ends_at > operation_at
      AND entitlement.starts_at < grant_crm_partner_access.ends_at
      AND entitlement.ends_at > grant_crm_partner_access.starts_at
  ) THEN
    RAISE EXCEPTION 'CRM Partner grant overlaps a pending or active grant' USING ERRCODE = '22023';
  END IF;

  INSERT INTO private.crm_partner_entitlements (
    id, organization_id, starts_at, ends_at, agreement_ref, granted_at
  ) VALUES (
    grant_uuid, org_uuid, starts_at, ends_at, agreement_ref, operation_at
  ) ON CONFLICT (id) DO NOTHING
  RETURNING * INTO inserted_grant;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'CRM Partner grant ID already used' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.platform_admin_audit_logs (
    actor_user_id, organization_id, action, new_values, created_at
  ) VALUES (
    actor_id, org_uuid, 'crm_partner_granted', to_jsonb(inserted_grant), operation_at
  );
END;
$$;

CREATE FUNCTION public.revoke_crm_partner_access(org_uuid uuid, grant_uuid uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  actor_id uuid := auth.uid();
  previous_grant private.crm_partner_entitlements%ROWTYPE;
  revoked_grant private.crm_partner_entitlements%ROWTYPE;
  operation_at timestamptz;
BEGIN
  IF actor_id IS NULL OR NOT private.is_platform_admin() THEN
    RAISE EXCEPTION 'Platform administrator access required' USING ERRCODE = '42501';
  END IF;

  PERFORM 1
  FROM public.platform_admins AS administrator
  WHERE administrator.user_id = actor_id AND administrator.role IN ('owner', 'admin')
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Platform administrator access required' USING ERRCODE = '42501';
  END IF;

  PERFORM 1 FROM public.organizations WHERE id = org_uuid FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Organization not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT entitlement.* INTO previous_grant
  FROM private.crm_partner_entitlements AS entitlement
  WHERE entitlement.organization_id = org_uuid AND entitlement.id = grant_uuid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'CRM Partner grant not found' USING ERRCODE = 'P0002';
  END IF;

  IF previous_grant.revoked_at IS NOT NULL THEN
    RETURN;
  END IF;

  operation_at := clock_timestamp();
  UPDATE private.crm_partner_entitlements AS entitlement SET revoked_at = operation_at
  WHERE entitlement.organization_id = org_uuid AND entitlement.id = grant_uuid
  RETURNING entitlement.* INTO revoked_grant;

  INSERT INTO public.platform_admin_audit_logs (
    actor_user_id, organization_id, action, previous_values, new_values, created_at
  ) VALUES (
    actor_id, org_uuid, 'crm_partner_revoked', to_jsonb(previous_grant), to_jsonb(revoked_grant), operation_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.grant_crm_partner_access(uuid, uuid, timestamptz, timestamptz, text)
FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.revoke_crm_partner_access(uuid, uuid)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.grant_crm_partner_access(uuid, uuid, timestamptz, timestamptz, text)
TO authenticated;
GRANT EXECUTE ON FUNCTION public.revoke_crm_partner_access(uuid, uuid)
TO authenticated;
