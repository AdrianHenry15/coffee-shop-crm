-- Managed CRM access has its own finite allowance. Billing plans and legacy
-- Partner bonuses remain independent inputs to existing capacity checks.
CREATE FUNCTION private.get_crm_partner_limit(resource_name text)
RETURNS integer
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE resource_name
    WHEN 'members' THEN 10
    WHEN 'customers' THEN 5000
    WHEN 'leads' THEN 3000
    WHEN 'estimates' THEN 250
    WHEN 'jobs' THEN 250
    WHEN 'templates' THEN 100
    WHEN 'template_versions' THEN 100
    WHEN 'items' THEN 1000
    WHEN 'image_slots' THEN 1000
    WHEN 'sections' THEN 30
  END;
$$;

REVOKE ALL ON FUNCTION private.get_crm_partner_limit(text)
FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION private.require_crm_capacity_access(org_uuid uuid)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  subscription_status text;
BEGIN
  SELECT s.status
  INTO subscription_status
  FROM public.organization_subscriptions AS s
  WHERE s.organization_id = org_uuid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Organization subscription not found'
      USING errcode = 'P0001';
  END IF;

  IF subscription_status NOT IN ('active', 'trialing')
    AND NOT private.has_crm_partner_access(org_uuid)
  THEN
    RAISE EXCEPTION 'Organization subscription is not active'
      USING errcode = 'P0001';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION private.require_crm_capacity_access(uuid)
FROM PUBLIC, anon, authenticated, service_role;

create or replace function private.get_effective_subscription_limit(
  org_uuid uuid,
  resource_name text
)
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  current_plan text;
  subscription_status text;
  managed_limit integer;
  existing_limit integer;
  benefit_level text;
  base_limit integer;
begin
  -- Only recognized resources are supported.
  if resource_name is null or resource_name not in (
    'members',
    'customers',
    'leads',
    'estimates',
    'jobs'
  ) then
    raise exception 'Unsupported subscription resource'
      using errcode = '22023';
  end if;

  -- Get the organization's subscription plan and standard limit.
  select
    p.id,
    s.status,
    case resource_name
      when 'members' then p.max_members
      when 'customers' then p.max_customers
      when 'leads' then p.max_leads
      when 'estimates' then p.max_estimates
      when 'jobs' then p.max_jobs
    end
  into current_plan, subscription_status, base_limit
  from public.organization_subscriptions s
  join public.billing_plans p
    on p.id = s.plan_id
  where s.organization_id = org_uuid;

  if not found then
    raise exception 'Organization subscription not found'
      using errcode = 'P0001';
  end if;

  if private.has_crm_partner_access(org_uuid) then
    managed_limit := private.get_crm_partner_limit(resource_name);

    -- Suspended billing and its legacy boosts do not contribute capacity.
    if subscription_status not in ('active', 'trialing') then
      return managed_limit;
    end if;
  end if;

  -- Resolve permanent Partner or active Partner+ eligibility.
  benefit_level :=
    private.get_organization_benefit_level(org_uuid);

  -- Legacy allowances remain an independent input when billing is usable.
  existing_limit := case
    when benefit_level = 'standard' then base_limit
    else case current_plan

    when 'free' then
      case benefit_level
        when 'partner' then
          case resource_name
            when 'members' then 3
            when 'customers' then 250
            when 'leads' then 250
            when 'estimates' then 100
            when 'jobs' then 100
          end

        when 'partner_plus' then
          case resource_name
            when 'members' then 5
            when 'customers' then 500
            when 'leads' then 500
            when 'estimates' then 250
            when 'jobs' then 250
          end
      end

    when 'starter' then
      case benefit_level
        when 'partner' then
          case resource_name
            when 'members' then 10
            when 'customers' then 2500
            when 'leads' then 1500
            else null
          end

        when 'partner_plus' then
          case resource_name
            when 'members' then 15
            when 'customers' then 5000
            when 'leads' then 3000
            else null
          end
      end

    when 'pro' then
      case resource_name
        when 'members' then
          case benefit_level
            when 'partner' then 25
            when 'partner_plus' then 40
          end
        else null
      end

    else base_limit
    end
  end;

  -- NULL already denotes unlimited under an independently available plan.
  if existing_limit is null then
    return null;
  end if;

  return greatest(existing_limit, managed_limit);
end;
$$;

-- This is an internal database helper.
-- Clients must not execute it directly.
revoke all on function private.get_effective_subscription_limit(uuid, text)
from public, anon, authenticated;

CREATE OR REPLACE FUNCTION private.enforce_subscription_limit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  resource_limit integer;
  resource_count integer;
  resource_name text;
BEGIN
  -- Serialize inserts within the same organization.
  PERFORM 1
  FROM public.organizations
  WHERE id = NEW.organization_id
  FOR UPDATE;

  PERFORM private.require_crm_capacity_access(NEW.organization_id);

  -- Platform owners and admins bypass contact caps only.
  IF TG_TABLE_NAME IN ('leads', 'customers')
    AND private.is_platform_admin()
  THEN
    RETURN NEW;
  END IF;

  resource_name := CASE TG_TABLE_NAME
    WHEN 'organization_members' THEN 'members'
    WHEN 'customers' THEN 'customers'
    WHEN 'leads' THEN 'leads'
    WHEN 'estimates' THEN 'estimates'
    WHEN 'jobs' THEN 'jobs'
    ELSE NULL
  END;

  IF resource_name IS NULL THEN
    RAISE EXCEPTION 'Unsupported subscription resource'
      USING errcode = '22023';
  END IF;

  resource_limit := private.get_effective_subscription_limit(
    NEW.organization_id,
    resource_name
  );

  -- NULL means unlimited.
  IF resource_limit IS NULL THEN
    RETURN NEW;
  END IF;

  CASE TG_TABLE_NAME
    WHEN 'organization_members' THEN
      SELECT count(*) INTO resource_count
      FROM public.organization_members
      WHERE organization_id = NEW.organization_id
        AND status = 'active';

    WHEN 'customers' THEN
      SELECT count(*) INTO resource_count
      FROM public.customers
      WHERE organization_id = NEW.organization_id;

    WHEN 'leads' THEN
      SELECT count(*) INTO resource_count
      FROM public.leads
      WHERE organization_id = NEW.organization_id;

    WHEN 'estimates' THEN
      SELECT count(*) INTO resource_count
      FROM public.estimates
      WHERE organization_id = NEW.organization_id;

    WHEN 'jobs' THEN
      SELECT count(*) INTO resource_count
      FROM public.jobs
      WHERE organization_id = NEW.organization_id;
  END CASE;

  IF resource_count >= resource_limit THEN
    RAISE EXCEPTION 'Subscription limit reached for %', TG_TABLE_NAME
      USING errcode = 'P0001';
  END IF;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_contact_import_capacity(
  p_organization_id uuid,
  p_resource text
)
RETURNS TABLE (
  resource_limit integer,
  used_count bigint,
  remaining_count bigint,
  is_unlimited boolean
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_limit integer;
  v_used bigint;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  IF p_resource IS NULL
    OR p_resource NOT IN ('leads', 'customers')
  THEN
    RAISE EXCEPTION 'Unsupported contact resource'
      USING ERRCODE = '22023';
  END IF;

  -- Admin exemptions affect capacity, not workspace access.
  IF NOT EXISTS (
    SELECT 1
    FROM public.organization_members AS m
    WHERE m.organization_id = p_organization_id
      AND m.user_id = v_user_id
      AND m.status = 'active'
  ) THEN
    RAISE EXCEPTION 'Organization access denied'
      USING ERRCODE = '42501';
  END IF;

  PERFORM private.require_crm_capacity_access(p_organization_id);

  -- NULL represents unlimited capacity.
  IF private.is_platform_admin() THEN
    v_limit := NULL;
  ELSE
    v_limit := private.get_effective_subscription_limit(
      p_organization_id,
      p_resource
    );
  END IF;

  IF p_resource = 'leads' THEN
    SELECT count(*)
    INTO v_used
    FROM public.leads AS l
    WHERE l.organization_id = p_organization_id;
  ELSE
    SELECT count(*)
    INTO v_used
    FROM public.customers AS c
    WHERE c.organization_id = p_organization_id;
  END IF;

  RETURN QUERY
  SELECT
    v_limit,
    v_used,
    CASE
      WHEN v_limit IS NULL THEN NULL::bigint
      ELSE greatest(0::bigint, v_limit::bigint - v_used)
    END,
    v_limit IS NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.get_contact_import_capacity(uuid, text)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.get_contact_import_capacity(uuid, text)
TO authenticated;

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
$$;

REVOKE ALL ON FUNCTION private.get_catalog_capacity_limit(uuid, text)
FROM PUBLIC, anon, authenticated, service_role;

-- Serialize new paid checkout with provisioning. Existing reservation updates
-- and Stripe reconciliation remain available for legitimate paid billing.
CREATE FUNCTION private.prevent_managed_crm_partner_checkout()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM 1
  FROM public.organizations
  WHERE id = NEW.organization_id
  FOR UPDATE;

  IF private.has_crm_partner_access(NEW.organization_id) THEN
    RAISE EXCEPTION 'CRM access is managed by Third Generation Studios'
      USING errcode = 'P0001';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.prevent_managed_crm_partner_checkout()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER prevent_managed_crm_partner_checkout
BEFORE INSERT ON public.stripe_checkout_reservations
FOR EACH ROW
WHEN (NEW.status = 'pending')
EXECUTE FUNCTION private.prevent_managed_crm_partner_checkout();
