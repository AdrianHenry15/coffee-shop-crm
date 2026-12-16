-- NULL represents an open-ended agreement. Finite agreements keep their
-- inclusive start and exclusive end. No grant or audit row needs a backfill.
ALTER TABLE private.crm_partner_entitlements
  ALTER COLUMN ends_at DROP NOT NULL,
  DROP CONSTRAINT crm_partner_entitlement_period,
  ADD CONSTRAINT crm_partner_entitlement_period CHECK (
    isfinite(starts_at)
    AND (ends_at IS NULL OR (isfinite(ends_at) AND starts_at < ends_at))
  );

-- The existing partial (organization_id, ends_at) index includes NULL ends
-- and continues to serve lookups of unrevoked grants by organization.
CREATE OR REPLACE FUNCTION private.has_crm_partner_access(org_uuid uuid)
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
      AND (entitlement.ends_at IS NULL OR entitlement.ends_at > statement_timestamp())
  );
$$;

CREATE OR REPLACE FUNCTION private.crm_partner_blocks_paid_upgrade(org_uuid uuid, as_of timestamptz)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM private.crm_partner_entitlements AS grant_row
    WHERE grant_row.organization_id = org_uuid
      AND grant_row.revoked_at IS NULL
      AND (grant_row.ends_at IS NULL OR grant_row.ends_at > as_of)
  );
$$;

CREATE OR REPLACE FUNCTION public.grant_crm_partner_access(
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

  IF grant_uuid IS NULL OR starts_at IS NULL OR NOT isfinite(starts_at)
    OR (ends_at IS NOT NULL AND (NOT isfinite(ends_at) OR ends_at <= starts_at))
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
  IF ends_at IS NOT NULL AND ends_at <= operation_at THEN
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
      AND (entitlement.ends_at IS NULL OR entitlement.ends_at > operation_at)
      AND tstzrange(entitlement.starts_at, entitlement.ends_at, '[)') &&
          tstzrange(grant_crm_partner_access.starts_at, grant_crm_partner_access.ends_at, '[)')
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

CREATE OR REPLACE FUNCTION public.list_platform_crm_partner_grants(org_uuid uuid)
RETURNS TABLE (
  grant_id uuid,
  starts_at timestamptz,
  ends_at timestamptz,
  agreement_ref text,
  status text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF (SELECT auth.uid()) IS NULL OR NOT private.is_platform_admin() THEN
    RAISE EXCEPTION 'Platform administrator access required' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT grant_row.id, grant_row.starts_at, grant_row.ends_at, grant_row.agreement_ref,
    CASE
      WHEN grant_row.revoked_at IS NOT NULL THEN 'revoked'
      WHEN grant_row.ends_at IS NOT NULL AND grant_row.ends_at <= statement_timestamp() THEN 'expired'
      WHEN grant_row.starts_at > statement_timestamp() THEN 'scheduled'
      ELSE 'active'
    END
  FROM private.crm_partner_entitlements AS grant_row
  WHERE grant_row.organization_id = org_uuid
  ORDER BY grant_row.granted_at DESC, grant_row.id;
END;
$$;
