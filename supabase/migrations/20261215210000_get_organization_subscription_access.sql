-- Expose only the effective access and limits needed by workspace settings.
CREATE FUNCTION public.get_organization_subscription_access(org_uuid uuid)
RETURNS TABLE (
  managed_partner_access boolean,
  legacy_benefit_level text,
  paid_upgrades_blocked boolean,
  capacity_available boolean,
  catalog_templates integer,
  catalog_versions_per_template integer,
  catalog_items integer,
  catalog_image_slots integer,
  catalog_sections_per_item integer
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  native_access boolean;
BEGIN
  IF (SELECT auth.uid()) IS NULL OR NOT private.is_org_member(org_uuid) THEN
    RAISE EXCEPTION 'Organization access denied' USING ERRCODE = '42501';
  END IF;

  SELECT subscription.status IN ('active', 'trialing')
  INTO native_access
  FROM public.organization_subscriptions AS subscription
  WHERE subscription.organization_id = org_uuid;

  IF NOT FOUND THEN
    RETURN;
  END IF;

  managed_partner_access := private.has_crm_partner_access(org_uuid);
  legacy_benefit_level := CASE WHEN native_access
    THEN private.get_organization_benefit_level(org_uuid)
    ELSE 'standard'
  END;
  paid_upgrades_blocked := private.crm_partner_blocks_paid_upgrade(
    org_uuid, statement_timestamp()
  );
  capacity_available := native_access OR managed_partner_access;

  IF capacity_available THEN
    catalog_templates := private.get_catalog_capacity_limit(org_uuid, 'templates');
    catalog_versions_per_template := private.get_catalog_capacity_limit(org_uuid, 'template_versions');
    catalog_items := private.get_catalog_capacity_limit(org_uuid, 'items');
    catalog_image_slots := private.get_catalog_capacity_limit(org_uuid, 'image_slots');
    catalog_sections_per_item := private.get_catalog_capacity_limit(org_uuid, 'sections');
  END IF;

  RETURN NEXT;
END;
$$;

REVOKE ALL ON FUNCTION public.get_organization_subscription_access(uuid)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_organization_subscription_access(uuid)
TO authenticated;
