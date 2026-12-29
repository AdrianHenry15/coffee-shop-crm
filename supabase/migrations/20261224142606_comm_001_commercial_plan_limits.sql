BEGIN;

-- COMM-001-A
-- Coffeeshop commercial subscription limits.
-- Preserve existing Partner and Partner+ benefits.
-- Stripe pricing remains managed through Stripe.
-- All monthly usage accounting uses UTC.
-- Prevent concurrent resource writes during migration initialization.
-- Requires the migration to execute within a single transaction.
LOCK TABLE
    public.organization_subscriptions,
    public.billing_plans,
    public.stripe_checkout_reservations,
    public.stripe_subscription_changes,
    public.organization_members,
    public.customers,
    public.leads,
    public.estimates,
    public.jobs
IN SHARE ROW EXCLUSIVE MODE;

-- Versioned legacy plan allowances.
CREATE TABLE private.legacy_billing_plan_limits (
  plan_id text PRIMARY KEY REFERENCES public.billing_plans (id),
  max_members integer,
  max_customers integer,
  max_leads integer,
  max_estimates integer,
  max_jobs integer
);

ALTER TABLE private.legacy_billing_plan_limits ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE private.legacy_billing_plan_limits
FROM
  PUBLIC,
  anon,
  authenticated,
  service_role;

-- Preserve original allowances before commercial limits change.
INSERT INTO
  private.legacy_billing_plan_limits
SELECT
  id,
  max_members,
  max_customers,
  max_leads,
  max_estimates,
  max_jobs
FROM
  public.billing_plans
WHERE
  id IN ('starter', 'pro');

-- Grandfathering is tied to the original subscription.
CREATE TABLE private.legacy_subscription_entitlements (
  organization_id uuid PRIMARY KEY REFERENCES public.organizations (id) ON DELETE CASCADE,
  plan_id text NOT NULL REFERENCES private.legacy_billing_plan_limits (plan_id),
  stripe_subscription_id text NOT NULL UNIQUE,
  stripe_price_id text NOT NULL,
  granted_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE private.legacy_subscription_entitlements ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE private.legacy_subscription_entitlements
FROM
  PUBLIC,
  anon,
  authenticated,
  service_role;

-- Preserve currently eligible paid subscriptions.
INSERT INTO
  private.legacy_subscription_entitlements (
    organization_id,
    plan_id,
    stripe_subscription_id,
    stripe_price_id
  )
SELECT
  organization_id,
  plan_id,
  stripe_subscription_id,
  stripe_price_id
FROM
  public.organization_subscriptions
WHERE
  plan_id IN ('starter', 'pro')
  AND status IN ('active', 'trialing')
  AND (
    stripe_subscription_status IN ('active', 'trialing')
    OR (
      stripe_subscription_status IN ('past_due', 'unpaid', 'paused')
      AND EXISTS (
        SELECT 1
        FROM public.stripe_subscription_changes c
        WHERE c.organization_id =
          organization_subscriptions.organization_id
          AND c.stripe_subscription_id =
            organization_subscriptions.stripe_subscription_id
          AND c.from_plan_id =
            organization_subscriptions.plan_id
          AND c.status IN (
            'pending', 'awaiting_payment', 'scheduled'
          )
      )
    )
  )
  AND NULLIF(stripe_subscription_id, '') IS NOT NULL
  AND NULLIF(stripe_price_id, '') IS NOT NULL;

-- Preserve temporarily unavailable paid subscriptions
-- using completed billing history.
INSERT INTO
  private.legacy_subscription_entitlements (
    organization_id,
    plan_id,
    stripe_subscription_id,
    stripe_price_id
  )
SELECT
  s.organization_id,
  history.plan_id,
  s.stripe_subscription_id,
  s.stripe_price_id
FROM
  public.organization_subscriptions s
  CROSS JOIN LATERAL (
    SELECT
      h.plan_id
    FROM
      (
        SELECT
          c.to_plan_id AS plan_id,
          c.updated_at AS recorded_at,
          1 AS priority
        FROM
          public.stripe_subscription_changes c
        WHERE
          c.organization_id = s.organization_id
          AND c.stripe_subscription_id = s.stripe_subscription_id
          AND c.status = 'completed'
        UNION ALL
        SELECT
          r.plan_id,
          r.updated_at,
          0 AS priority
        FROM
          public.stripe_checkout_reservations r
        WHERE
          r.organization_id = s.organization_id
          AND r.stripe_subscription_id = s.stripe_subscription_id
          AND r.status = 'completed'
      ) h
    ORDER BY
      h.recorded_at DESC,
      h.priority DESC
    LIMIT
      1
  ) history
WHERE
  s.plan_id = 'free'
  AND s.stripe_subscription_status IN ('past_due', 'unpaid', 'paused')
  AND history.plan_id IN ('starter', 'pro')
  AND NULLIF(s.stripe_subscription_id, '') IS NOT NULL
  AND NULLIF(s.stripe_price_id, '') IS NOT NULL
ON CONFLICT (organization_id) DO NOTHING;

CREATE FUNCTION private.reconcile_legacy_entitlement () RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET
  search_path = '' AS $$ BEGIN
DELETE FROM private.legacy_subscription_entitlements AS e
WHERE e.organization_id = NEW.organization_id
    AND (
        -- Replacement subscription.
        NEW.stripe_subscription_id IS DISTINCT
        FROM e.stripe_subscription_id -- Terminal cancellation.
            OR NEW.stripe_subscription_status IN (
                'canceled',
                'incomplete_expired'
            ) -- Changed paid plan.
            OR (
                NEW.plan_id IN ('starter', 'pro')
                AND NEW.plan_id IS DISTINCT
                FROM e.plan_id
            )
    );
RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.reconcile_legacy_entitlement ()
FROM
  PUBLIC,
  anon,
  authenticated,
  service_role;

CREATE TRIGGER reconcile_legacy_entitlement
AFTER UPDATE ON public.organization_subscriptions FOR EACH ROW
EXECUTE FUNCTION private.reconcile_legacy_entitlement ();

UPDATE public.billing_plans AS p
SET
  max_members = v.max_members,
  max_customers = v.max_customers,
  max_leads = v.max_leads,
  max_estimates = v.max_estimates,
  max_jobs = v.max_jobs
FROM
  (
    VALUES
      ('free', 1, 50, 25, 5, 10),
      ('starter', 3, 500, 250, 100, 100),
      ('pro', 10, 5000, 2500, 500, 500)
  ) AS v (
    id,
    max_members,
    max_customers,
    max_leads,
    max_estimates,
    max_jobs
  )
WHERE
  p.id = v.id;

-- Persistent monthly creation quotas.
CREATE TABLE private.subscription_monthly_usage (
  organization_id uuid NOT NULL REFERENCES public.organizations (id) ON DELETE CASCADE,
  resource text NOT NULL CHECK (resource IN ('estimates', 'jobs')),
  period_start date NOT NULL,
  used bigint NOT NULL DEFAULT 0 CHECK (used >= 0),
  PRIMARY KEY (organization_id, resource, period_start)
);

ALTER TABLE private.subscription_monthly_usage ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE private.subscription_monthly_usage
FROM
  PUBLIC,
  anon,
  authenticated,
  service_role;

-- Consistent UTC calendar month.
CREATE FUNCTION private.subscription_usage_month () RETURNS date LANGUAGE sql STABLE
SET
  search_path = '' AS $$
SELECT date_trunc(
        'month',
        now() AT TIME ZONE 'UTC'
    )::date;
$$;

REVOKE ALL ON FUNCTION private.subscription_usage_month ()
FROM
  PUBLIC,
  anon,
  authenticated,
  service_role;

-- Initialize usage from surviving records.
INSERT INTO
  private.subscription_monthly_usage (organization_id, resource, period_start, used)
SELECT
  organization_id,
  'estimates',
  date_trunc('month', created_at AT TIME ZONE 'UTC')::date,
  count(*)
FROM
  public.estimates
GROUP BY
  organization_id,
  3
UNION ALL
SELECT
  organization_id,
  'jobs',
  date_trunc('month', created_at AT TIME ZONE 'UTC')::date,
  count(*)
FROM
  public.jobs
GROUP BY
  organization_id,
  3;

CREATE FUNCTION private.consume_monthly_subscription_usage (
  org_uuid uuid,
  resource_name text,
  resource_limit integer
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET
  search_path = '' AS $$
DECLARE current_period date := private.subscription_usage_month();
current_usage bigint;
BEGIN IF resource_name IS NULL
OR resource_name NOT IN ('estimates', 'jobs') THEN RAISE EXCEPTION 'Unsupported monthly resource' USING errcode = '22023';
END IF;
INSERT INTO private.subscription_monthly_usage (
        organization_id,
        resource,
        period_start,
        used
    )
VALUES (
        org_uuid,
        resource_name,
        current_period,
        0
    ) ON CONFLICT DO NOTHING;
UPDATE private.subscription_monthly_usage AS u
SET used = u.used + 1
WHERE u.organization_id = org_uuid
    AND u.resource = resource_name
    AND u.period_start = current_period
    AND (
        resource_limit IS NULL
        OR u.used < resource_limit
    )
RETURNING u.used INTO current_usage;
IF NOT FOUND THEN RAISE EXCEPTION 'Subscription limit reached for %',
resource_name USING errcode = 'P0001';
END IF;
END;
$$;

REVOKE ALL ON FUNCTION private.consume_monthly_subscription_usage (uuid, text, integer)
FROM
  PUBLIC,
  anon,
  authenticated,
  service_role;

-- Preserve existing capacity access and Partner benefits.
CREATE OR REPLACE FUNCTION private.enforce_subscription_limit () RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET
  search_path = '' AS $$
DECLARE resource_limit integer;
resource_count bigint;
resource_name text;
BEGIN -- Serialize capacity checks within an organization.
PERFORM 1
FROM public.organizations
WHERE id = NEW.organization_id FOR
UPDATE;
PERFORM private.require_crm_capacity_access(NEW.organization_id);
-- Preserve platform administrator contact exemptions.
IF TG_TABLE_NAME IN ('leads', 'customers')
AND private.is_platform_admin() THEN RETURN NEW;
END IF;
resource_name := CASE
    TG_TABLE_NAME
    WHEN 'organization_members' THEN 'members'
    WHEN 'customers' THEN 'customers'
    WHEN 'leads' THEN 'leads'
    WHEN 'estimates' THEN 'estimates'
    WHEN 'jobs' THEN 'jobs'
    ELSE NULL
END;
IF resource_name IS NULL THEN RAISE EXCEPTION 'Unsupported subscription resource' USING errcode = '22023';
END IF;
-- Monthly quotas are enforced after successful insertion.
IF resource_name IN ('estimates', 'jobs') THEN RETURN NEW;
END IF;
-- Inactive leads do not consume active lead capacity.
IF resource_name = 'leads' THEN IF NEW.deleted_at IS NOT NULL
OR NEW.status IS NULL
OR NEW.status NOT IN ('new', 'contacted', 'qualified') THEN RETURN NEW;
END IF;
END IF;
resource_limit := private.get_effective_subscription_limit(NEW.organization_id, resource_name);
IF resource_limit IS NULL THEN RETURN NEW;
END IF;
CASE
    resource_name
    WHEN 'members' THEN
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
WHERE organization_id = NEW.organization_id
    AND deleted_at IS NULL
    AND status IN (
        'new',
        'contacted',
        'qualified'
    );
END CASE
;
IF resource_count >= resource_limit THEN RAISE EXCEPTION 'Subscription limit reached for %',
TG_TABLE_NAME USING errcode = 'P0001';
END IF;
RETURN NEW;
END;
$$;

-- Restoring or reopening an inactive lead consumes capacity.
CREATE TRIGGER enforce_lead_reactivation_limit
BEFORE UPDATE OF status,
deleted_at ON public.leads FOR EACH ROW WHEN (
  (
    OLD.deleted_at IS NULL
    AND OLD.status IN ('new', 'contacted', 'qualified')
  ) IS NOT TRUE
  AND (
    NEW.deleted_at IS NULL
    AND NEW.status IN ('new', 'contacted', 'qualified')
  ) IS TRUE
)
EXECUTE FUNCTION private.enforce_subscription_limit ();

-- Consume quota only for successfully inserted records.
CREATE FUNCTION private.enforce_monthly_creation_quota () RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET
  search_path = '' AS $$
DECLARE resource_limit integer;
BEGIN IF TG_TABLE_NAME NOT IN ('estimates', 'jobs') THEN RAISE EXCEPTION 'Unsupported monthly resource' USING errcode = '22023';
END IF;
PERFORM 1
FROM public.organizations
WHERE id = NEW.organization_id FOR
UPDATE;
PERFORM private.require_crm_capacity_access(NEW.organization_id);
resource_limit := private.get_effective_subscription_limit(NEW.organization_id, TG_TABLE_NAME);
PERFORM private.consume_monthly_subscription_usage(
    NEW.organization_id,
    TG_TABLE_NAME,
    resource_limit
);
RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.enforce_monthly_creation_quota ()
FROM
  PUBLIC,
  anon,
  authenticated,
  service_role;

CREATE TRIGGER enforce_estimate_monthly_quota
AFTER INSERT ON public.estimates FOR EACH ROW
EXECUTE FUNCTION private.enforce_monthly_creation_quota ();

CREATE TRIGGER enforce_job_monthly_quota
AFTER INSERT ON public.jobs FOR EACH ROW
EXECUTE FUNCTION private.enforce_monthly_creation_quota ();

CREATE FUNCTION private.get_monthly_subscription_usage (org_uuid uuid, resource_name text) RETURNS bigint LANGUAGE plpgsql STABLE SECURITY DEFINER
SET
  search_path = '' AS $$ BEGIN IF (
        SELECT auth.uid()
    ) IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000';
END IF;
IF NOT private.is_org_member(org_uuid) THEN RAISE EXCEPTION 'Organization access denied' USING errcode = '42501';
END IF;
IF resource_name IS NULL
OR resource_name NOT IN ('estimates', 'jobs') THEN RAISE EXCEPTION 'Unsupported monthly resource' USING errcode = '22023';
END IF;
RETURN COALESCE(
    (
        SELECT u.used
        FROM private.subscription_monthly_usage AS u
        WHERE u.organization_id = org_uuid
            AND u.resource = resource_name
            AND u.period_start = private.subscription_usage_month()
    ),
    0::bigint
);
END;
$$;

REVOKE ALL ON FUNCTION private.get_monthly_subscription_usage (uuid, text)
FROM
  PUBLIC,
  anon,
  authenticated,
  service_role;

GRANT
EXECUTE ON FUNCTION private.get_monthly_subscription_usage (uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_organization_subscription_usage (org_uuid uuid) RETURNS TABLE (
  plan_id text,
  plan_name text,
  subscription_status text,
  resource text,
  used bigint,
  resource_limit integer
) LANGUAGE plpgsql SECURITY INVOKER
SET
  search_path = '' AS $$ BEGIN IF (
        SELECT auth.uid()
    ) IS NULL THEN RAISE EXCEPTION 'Authentication required' USING errcode = '28000';
END IF;
IF NOT private.is_org_member(org_uuid) THEN RAISE EXCEPTION 'Organization access denied' USING errcode = '42501';
END IF;
RETURN QUERY
SELECT p.id,
    p.name,
    s.status,
    r.resource,
    r.used,
    private.get_subscription_usage_limit(org_uuid, r.resource)
FROM public.organization_subscriptions AS s
    JOIN public.billing_plans AS p ON p.id = s.plan_id
    CROSS JOIN LATERAL (
        VALUES (
                'members'::text,
                (
                    SELECT count(*)
                    FROM public.organization_members AS m
                    WHERE m.organization_id = org_uuid
                        AND m.status = 'active'
                )
            ),
            (
                'customers'::text,
                (
                    SELECT count(*)
                    FROM public.customers AS c
                    WHERE c.organization_id = org_uuid
                )
            ),
            (
                'leads'::text,
                (
                    SELECT count(*)
                    FROM public.leads AS l
                    WHERE l.organization_id = org_uuid
                        AND l.deleted_at IS NULL
                        AND l.status IN (
                            'new',
                            'contacted',
                            'qualified'
                        )
                )
            ),
            (
                'estimates'::text,
                private.get_monthly_subscription_usage(
                    org_uuid,
                    'estimates'
                )
            ),
            (
                'jobs'::text,
                private.get_monthly_subscription_usage(
                    org_uuid,
                    'jobs'
                )
            )
    ) AS r(resource, used)
WHERE s.organization_id = org_uuid;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_contact_import_capacity (p_organization_id uuid, p_resource text) RETURNS TABLE (
  resource_limit integer,
  used_count bigint,
  remaining_count bigint,
  is_unlimited boolean
) LANGUAGE plpgsql STABLE SECURITY DEFINER
SET
  search_path = '' AS $$
DECLARE v_user_id uuid := auth.uid();
v_limit integer;
v_used bigint;
BEGIN IF v_user_id IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
END IF;
IF p_resource IS NULL
OR p_resource NOT IN ('leads', 'customers') THEN RAISE EXCEPTION 'Unsupported contact resource' USING ERRCODE = '22023';
END IF;
IF NOT EXISTS (
    SELECT 1
    FROM public.organization_members AS m
    WHERE m.organization_id = p_organization_id
        AND m.user_id = v_user_id
        AND m.status = 'active'
) THEN RAISE EXCEPTION 'Organization access denied' USING ERRCODE = '42501';
END IF;
PERFORM private.require_crm_capacity_access(p_organization_id);
IF private.is_platform_admin() THEN v_limit := NULL;
ELSE v_limit := private.get_effective_subscription_limit(p_organization_id, p_resource);
END IF;
IF p_resource = 'leads' THEN
SELECT count(*) INTO v_used
FROM public.leads AS l
WHERE l.organization_id = p_organization_id
    AND l.deleted_at IS NULL
    AND l.status IN (
        'new',
        'contacted',
        'qualified'
    );
ELSE
SELECT count(*) INTO v_used
FROM public.customers AS c
WHERE c.organization_id = p_organization_id;
END IF;
RETURN QUERY
SELECT v_limit,
    v_used,
    CASE
        WHEN v_limit IS NULL THEN NULL::bigint
        ELSE greatest(
            0::bigint,
            v_limit::bigint - v_used
        )
    END,
    v_limit IS NULL;
END;
$$;

-- Resolve legacy and commercial entitlements.
create or replace function private.get_effective_subscription_limit (org_uuid uuid, resource_name text) returns integer language plpgsql stable security definer
set
  search_path = '' as $$
declare current_plan text;
subscription_status text;
managed_limit integer;
existing_limit integer;
benefit_level text;
base_limit integer;
begin -- Only recognized resources are supported.
if resource_name is null
or resource_name not in (
    'members',
    'customers',
    'leads',
    'estimates',
    'jobs'
) then raise exception 'Unsupported subscription resource' using errcode = '22023';
end if;
-- Get the organization's subscription plan and standard limit.
select p.id,
    s.status,
    case
        resource_name
        when 'members' then p.max_members
        when 'customers' then p.max_customers
        when 'leads' then p.max_leads
        when 'estimates' then p.max_estimates
        when 'jobs' then p.max_jobs
    end into current_plan,
    subscription_status,
    base_limit
from public.organization_subscriptions s
    join public.billing_plans p on p.id = s.plan_id
where s.organization_id = org_uuid;
if not found then raise exception 'Organization subscription not found' using errcode = 'P0001';
end if;
if private.has_crm_partner_access(org_uuid) then managed_limit := private.get_crm_partner_limit(resource_name);
-- Suspended billing and its legacy boosts do not contribute capacity.
if subscription_status not in ('active', 'trialing') then return managed_limit;
end if;
end if;
-- Resolve grandfathered base allowances.
if exists (
    select 1
    from private.legacy_subscription_entitlements e
        join public.organization_subscriptions s on s.organization_id = e.organization_id
    where e.organization_id = org_uuid
        and e.plan_id = s.plan_id
        and e.stripe_subscription_id = s.stripe_subscription_id
        and s.status in ('active', 'trialing')
        and s.stripe_subscription_status in ('active', 'trialing')
) then
select case
        resource_name
        when 'members' then l.max_members
        when 'customers' then l.max_customers
        when 'leads' then l.max_leads
        when 'estimates' then l.max_estimates
        when 'jobs' then l.max_jobs
    end into base_limit
from private.legacy_billing_plan_limits l
where l.plan_id = current_plan;
end if;
-- Resolve permanent Partner or active Partner+ eligibility.
benefit_level := private.get_organization_benefit_level(org_uuid);
-- Legacy allowances remain an independent input when billing is usable.
existing_limit := case
    when benefit_level = 'standard' then base_limit
    else case
        current_plan
        when 'free' then case
            benefit_level
            when 'partner' then case
                resource_name
                when 'members' then 3
                when 'customers' then 250
                when 'leads' then 250
                when 'estimates' then 100
                when 'jobs' then 100
            end
            when 'partner_plus' then case
                resource_name
                when 'members' then 5
                when 'customers' then 500
                when 'leads' then 500
                when 'estimates' then 250
                when 'jobs' then 250
            end
        end
        when 'starter' then case
            benefit_level
            when 'partner' then case
                resource_name
                when 'members' then 10
                when 'customers' then 2500
                when 'leads' then 1500
                else null
            end
            when 'partner_plus' then case
                resource_name
                when 'members' then 15
                when 'customers' then 5000
                when 'leads' then 3000
                else null
            end
        end
        when 'pro' then case
            resource_name
            when 'members' then case
                benefit_level
                when 'partner' then 25
                when 'partner_plus' then 40
            end
            else null
        end
        else base_limit
    end
end;
-- NULL already denotes unlimited under an independently available plan.
if existing_limit is null then return null;
end if;
return greatest(existing_limit, managed_limit);
end;
$$;

-- This is an internal database helper.
-- Clients must not execute it directly.
revoke all on function private.get_effective_subscription_limit (uuid, text)
from
  public,
  anon,
  authenticated;

COMMIT;
