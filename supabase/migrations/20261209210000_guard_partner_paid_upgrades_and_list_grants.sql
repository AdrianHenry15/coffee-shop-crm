-- A scheduled grant must also block new upgrades. A Stripe operation that
-- starts before its activation can still be unresolved when the grant begins.
CREATE FUNCTION private.crm_partner_blocks_paid_upgrade(org_uuid uuid, as_of timestamptz)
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
      AND grant_row.ends_at > as_of
  );
$$;

REVOKE ALL ON FUNCTION private.crm_partner_blocks_paid_upgrade(uuid, timestamptz)
FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.crm_partner_blocks_paid_upgrade(org_uuid uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF (SELECT auth.uid()) IS NULL OR NOT private.is_org_owner(org_uuid) THEN
    RAISE EXCEPTION 'Workspace owner access required' USING ERRCODE = '42501';
  END IF;

  RETURN private.crm_partner_blocks_paid_upgrade(org_uuid, statement_timestamp());
END;
$$;

REVOKE ALL ON FUNCTION public.crm_partner_blocks_paid_upgrade(uuid)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.crm_partner_blocks_paid_upgrade(uuid) TO authenticated;

-- Both paths lock the same organization before checking the opposite table.
-- If the upgrade wins, grant creation must wait for billing reconciliation.
CREATE FUNCTION private.prevent_paid_upgrade_for_crm_partner()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.organizations WHERE id = NEW.organization_id FOR UPDATE;

  IF private.crm_partner_blocks_paid_upgrade(NEW.organization_id, clock_timestamp()) THEN
    RAISE EXCEPTION 'CRM Partner access blocks new paid upgrades' USING ERRCODE = 'P0001';
  END IF;

  RETURN NEW;
END;
$$;

CREATE TRIGGER prevent_paid_upgrade_for_crm_partner
BEFORE INSERT ON public.stripe_subscription_changes
FOR EACH ROW
WHEN (NEW.change_type = 'upgrade' AND NEW.status IN ('pending', 'awaiting_payment', 'scheduled'))
EXECUTE FUNCTION private.prevent_paid_upgrade_for_crm_partner();

CREATE FUNCTION private.prevent_crm_partner_grant_during_upgrade()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- The operator grant RPC already holds this lock. Also enforce this
  -- invariant at the table boundary for trusted maintenance operations.
  PERFORM 1 FROM public.organizations WHERE id = NEW.organization_id FOR UPDATE;

  IF EXISTS (
    SELECT 1
    FROM public.stripe_subscription_changes AS change
    WHERE change.organization_id = NEW.organization_id
      AND change.change_type = 'upgrade'
      AND change.status IN ('pending', 'awaiting_payment', 'scheduled')
  ) THEN
    RAISE EXCEPTION 'Reconcile the pending Stripe upgrade before granting CRM Partner access'
      USING ERRCODE = 'P0001';
  END IF;

  RETURN NEW;
END;
$$;

CREATE TRIGGER prevent_crm_partner_grant_during_upgrade
BEFORE INSERT ON private.crm_partner_entitlements
FOR EACH ROW
WHEN (NEW.revoked_at IS NULL)
EXECUTE FUNCTION private.prevent_crm_partner_grant_during_upgrade();

REVOKE ALL ON FUNCTION private.prevent_paid_upgrade_for_crm_partner(),
  private.prevent_crm_partner_grant_during_upgrade()
FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.list_platform_crm_partner_grants(org_uuid uuid)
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
      WHEN grant_row.ends_at <= statement_timestamp() THEN 'expired'
      WHEN grant_row.starts_at > statement_timestamp() THEN 'scheduled'
      ELSE 'active'
    END
  FROM private.crm_partner_entitlements AS grant_row
  WHERE grant_row.organization_id = org_uuid
  ORDER BY grant_row.granted_at DESC, grant_row.id;
END;
$$;

REVOKE ALL ON FUNCTION public.list_platform_crm_partner_grants(uuid)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.list_platform_crm_partner_grants(uuid) TO authenticated;
