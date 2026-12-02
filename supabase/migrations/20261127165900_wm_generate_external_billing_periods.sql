begin;

create function public.wm_generate_external_billing_periods()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  website_record record;
  plan_record public.wm_maintenance_plans%rowtype;
  local_month date;
  inserted_count integer;
  generated_count integer := 0;
begin
  -- Use the same website lock order as plan editing and manual
  -- billing-period preparation.
  for website_record in
    select website.id
    from public.wm_websites as website
    join public.wm_maintenance_plans as plan
      on plan.website_id = website.id
    order by website.id
    for update of website
  loop
    -- Read the current plan after obtaining the website lock.
    select *
    into plan_record
    from public.wm_maintenance_plans
    where website_id = website_record.id
    for update;

    if not found then
      continue;
    end if;

    if plan_record.status <> 'active'
       or plan_record.collection_method <> 'external' then
      continue;
    end if;

    select date_trunc(
      'month',
      now() at time zone coalesce(
        organization.timezone,
        'America/New_York'
      )
    )::date
    into local_month
    from public.wm_websites as website
    join public.organizations as organization
      on organization.id = website.organization_id
    where website.id = website_record.id;

    if local_month is null then
      raise exception 'Could not determine the billing month.'
        using errcode = '22023';
    end if;

    if plan_record.starts_on > local_month then
      continue;
    end if;

    -- A verified live Stripe connection owns automatic billing.
    -- Keep historical outside-payment records untouched.
    if exists (
      select 1
      from public.wm_stripe_website_accounts as account
      where account.website_id = website_record.id
        and account.stripe_livemode
    ) then
      continue;
    end if;

    -- Legacy links do not identify test/live mode.
    -- Require manual reconciliation instead of assuming external billing.
    if exists (
      select 1
      from public.wm_website_billing as billing
      where billing.website_id = website_record.id
    ) then
      continue;
    end if;

    -- Once the approved Stripe start month arrives, do not create
    -- an outside-payment balance, even if enrollment is unfinished.
    if exists (
      select 1
      from public.wm_stripe_enrollment_approvals as approval
      where approval.website_id = website_record.id
        and approval.approved
        and approval.first_charge_on <= local_month
    ) then
      continue;
    end if;

    insert into public.wm_maintenance_billing_periods (
      website_id,
      report_month,
      due_on,
      amount_due_cents,
      currency
    )
    values (
      website_record.id,
      local_month,
      local_month,
      plan_record.monthly_amount_cents,
      plan_record.currency
    )
    on conflict (website_id, report_month) do nothing;

    get diagnostics inserted_count = row_count;

    generated_count := generated_count + inserted_count;
  end loop;

  return generated_count;
end;
$$;

revoke all
  on function public.wm_generate_external_billing_periods()
  from public, anon, authenticated;

grant execute
  on function public.wm_generate_external_billing_periods()
  to service_role;

commit;