BEGIN;

LOCK TABLE private.catalog_capacity_limits
IN SHARE ROW EXCLUSIVE MODE;

CREATE TABLE private.legacy_catalog_item_limits (
    plan_id text PRIMARY KEY
        REFERENCES public.billing_plans(id),
    max_items integer NOT NULL CHECK (max_items >= 0)
);

ALTER TABLE private.legacy_catalog_item_limits
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON private.legacy_catalog_item_limits
FROM PUBLIC, anon, authenticated, service_role;

INSERT INTO private.legacy_catalog_item_limits (
    plan_id,
    max_items
)
SELECT plan_id, max_items
FROM private.catalog_capacity_limits
WHERE plan_id IN ('starter', 'pro');

UPDATE private.catalog_capacity_limits
SET max_items = CASE plan_id
    WHEN 'free' THEN 10
    WHEN 'starter' THEN 100
    WHEN 'pro' THEN 1000
END
WHERE plan_id IN ('free', 'starter', 'pro');

CREATE OR REPLACE FUNCTION private.get_catalog_capacity_limit(p_organization_id uuid, p_resource text)
 RETURNS integer
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_limit integer;
  v_status text;
  v_benefit_level text;
  v_benefit_limit integer;
  v_managed_limit integer;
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

  IF private.has_crm_partner_access(p_organization_id) THEN
    v_managed_limit := private.get_crm_partner_limit(p_resource);
  END IF;

  IF v_status IS NULL OR v_status NOT IN ('active', 'trialing') THEN
    IF v_managed_limit IS NULL THEN
      RAISE EXCEPTION 'Organization subscription is not active'
        USING ERRCODE = 'P0001';
    END IF;

    RETURN v_managed_limit;
  END IF;

  -- Preserve original catalog item allowances for legacy subscribers.
  IF p_resource = 'items' THEN
    SELECT greatest(v_limit, l.max_items)
    INTO v_limit
    FROM public.organization_subscriptions s
    JOIN private.legacy_subscription_entitlements e
      ON e.organization_id = s.organization_id
      AND e.plan_id = s.plan_id
      AND e.stripe_subscription_id = s.stripe_subscription_id
    JOIN private.legacy_catalog_item_limits l
      ON l.plan_id = e.plan_id
    WHERE s.organization_id = p_organization_id
      AND s.status IN ('active', 'trialing');

    IF NOT FOUND THEN
      SELECT l.max_items
      INTO v_limit
      FROM public.organization_subscriptions s
      JOIN private.catalog_capacity_limits l
        ON l.plan_id = s.plan_id
      WHERE s.organization_id = p_organization_id;
    END IF;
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
  RETURN greatest(v_limit, v_benefit_limit, v_managed_limit);
END;
$function$;

COMMIT;
