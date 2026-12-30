BEGIN;

-- Preserve grandfathered allowances while the existing
-- application entitlement remains active.
-- Verified plan changes and cancellation still revoke
-- legacy entitlements through the reconciliation trigger.

CREATE OR REPLACE FUNCTION private.get_effective_subscription_limit(org_uuid uuid, resource_name text)
 RETURNS integer
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;

COMMIT;