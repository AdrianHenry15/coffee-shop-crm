CREATE OR REPLACE FUNCTION private.get_catalog_capacity_limit(
  p_organization_id uuid,
  p_resource text
)
RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_limit integer;
  v_status text;
  v_benefit_level text;
  v_benefit_limit integer;
BEGIN
  IF p_resource IS NULL OR p_resource NOT IN (
    'templates',
    'template_versions',
    'items',
    'image_slots',
    'sections'
  ) THEN
    RAISE EXCEPTION 'Unsupported catalog resource'
      USING ERRCODE = '22023';
  END IF;

  SELECT
    s.status,
    CASE p_resource
      WHEN 'templates' THEN l.max_templates
      WHEN 'template_versions' THEN l.max_versions_per_template
      WHEN 'items' THEN l.max_items
      WHEN 'image_slots' THEN l.max_image_slots
      WHEN 'sections' THEN l.max_sections_per_item
    END
  INTO v_status, v_limit
  FROM public.organization_subscriptions AS s
  JOIN private.catalog_capacity_limits AS l
    ON l.plan_id = s.plan_id
  WHERE s.organization_id = p_organization_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Catalog subscription configuration not found'
      USING ERRCODE = 'P0001';
  END IF;

  -- Benefits do not bypass subscription suspension.
  IF v_status IS NULL OR v_status NOT IN ('active', 'trialing') THEN
    RAISE EXCEPTION 'Organization subscription is not active'
      USING ERRCODE = 'P0001';
  END IF;

  v_benefit_level :=
    private.get_organization_benefit_level(p_organization_id);

  v_benefit_limit :=
    CASE v_benefit_level
      WHEN 'partner' THEN
        CASE p_resource
          WHEN 'templates' THEN 25
          WHEN 'template_versions' THEN 50
          WHEN 'items' THEN 250
          WHEN 'image_slots' THEN 500
          WHEN 'sections' THEN 30
        END
      WHEN 'partner_plus' THEN
        CASE p_resource
          WHEN 'templates' THEN 100
          WHEN 'template_versions' THEN 100
          WHEN 'items' THEN 1000
          WHEN 'image_slots' THEN 2000
          WHEN 'sections' THEN 30
        END
      ELSE 0
    END;

  -- Benefits can increase capacity, never reduce paid allowances.
  RETURN greatest(v_limit, v_benefit_limit);
END;
$$;

REVOKE ALL ON FUNCTION private.get_catalog_capacity_limit(uuid, text)
FROM PUBLIC, anon, authenticated, service_role;