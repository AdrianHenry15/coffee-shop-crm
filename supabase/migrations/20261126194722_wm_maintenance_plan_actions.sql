begin;

create function public.wm_save_maintenance_plan(
  p_website_id uuid,
  p_name text,
  p_monthly_amount_cents integer,
  p_starts_on date,
  p_status text,
  p_agreement_terms text,
  p_expected_updated_at timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  saved_plan public.wm_maintenance_plans%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Sign in to manage maintenance plans.'
      using errcode = '42501';
  end if;

  -- Serialize plan changes and billing-period creation per website.
  perform 1
  from public.wm_websites
  where id = p_website_id
    and website_manager_private.can_manage_website(id)
  for update;

  if not found then
    raise exception 'You cannot manage this website.'
      using errcode = '42501';
  end if;

  if p_name is null
     or char_length(btrim(p_name)) not between 1 and 160
     or p_monthly_amount_cents is null
     or p_monthly_amount_cents <= 0
     or p_starts_on is null
     or extract(day from p_starts_on) <> 1
     or p_status is null
     or p_status not in ('active', 'paused', 'canceled')
     or char_length(coalesce(p_agreement_terms, '')) > 5000 then
    raise exception 'Enter valid maintenance plan details.'
      using errcode = '22023';
  end if;

  select *
  into saved_plan
  from public.wm_maintenance_plans
  where website_id = p_website_id
  for update;

  if found then
    if p_expected_updated_at is null
       or saved_plan.updated_at <> p_expected_updated_at then
      raise exception 'This plan changed. Refresh before saving.'
        using errcode = '40001';
    end if;

    if exists (
      select 1
      from public.wm_maintenance_billing_periods
      where website_id = p_website_id
        and report_month < p_starts_on
    ) then
      raise exception
        'The start month cannot be later than an existing billing period.'
        using errcode = '22023';
    end if;

    update public.wm_maintenance_plans
    set
      name = btrim(p_name),
      monthly_amount_cents = p_monthly_amount_cents,
      starts_on = p_starts_on,
      status = p_status,
      agreement_terms = btrim(coalesce(p_agreement_terms, '')),
      updated_at = clock_timestamp()
    where website_id = p_website_id
    returning * into saved_plan;
  else
    if p_expected_updated_at is not null then
      raise exception 'This plan changed. Refresh before saving.'
        using errcode = '40001';
    end if;

    insert into public.wm_maintenance_plans (
      website_id,
      name,
      monthly_amount_cents,
      starts_on,
      status,
      agreement_terms
    )
    values (
      p_website_id,
      btrim(p_name),
      p_monthly_amount_cents,
      p_starts_on,
      p_status,
      btrim(coalesce(p_agreement_terms, ''))
    )
    returning * into saved_plan;
  end if;

  return to_jsonb(saved_plan);
end;
$$;

create function public.wm_prepare_maintenance_billing_period(
  p_website_id uuid,
  p_month date,
  p_amount_due_cents integer default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  plan_record public.wm_maintenance_plans%rowtype;
  period_id uuid;
  local_month date;
  amount_due integer;
begin
  if auth.uid() is null then
    raise exception 'Sign in to manage billing.'
      using errcode = '42501';
  end if;

  perform 1
  from public.wm_websites
  where id = p_website_id
    and website_manager_private.can_manage_website(id)
  for update;

  if not found then
    raise exception 'You cannot manage this website.'
      using errcode = '42501';
  end if;

  select *
  into plan_record
  from public.wm_maintenance_plans
  where website_id = p_website_id;

  if not found then
    raise exception 'Configure a maintenance plan first.'
      using errcode = '22023';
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
  where website.id = p_website_id;

  if p_month is null
     or extract(day from p_month) <> 1
     or p_month < plan_record.starts_on
     or p_month > local_month then
    raise exception
      'Choose a month between the plan start and the current month.'
      using errcode = '22023';
  end if;

  -- Repeated preparation never changes an existing charge.
  select id
  into period_id
  from public.wm_maintenance_billing_periods
  where website_id = p_website_id
    and report_month = p_month;

  if found then
    return period_id;
  end if;

  if plan_record.status <> 'active' and p_month = local_month then
    raise exception
      'Reactivate the plan before creating a current-month charge.'
      using errcode = '22023';
  end if;

  amount_due := coalesce(
    p_amount_due_cents,
    plan_record.monthly_amount_cents
  );

  if amount_due <= 0 then
    raise exception 'Enter a positive billing amount.'
      using errcode = '22023';
  end if;

  insert into public.wm_maintenance_billing_periods (
    website_id,
    report_month,
    due_on,
    amount_due_cents,
    currency
  )
  values (
    p_website_id,
    p_month,
    p_month,
    amount_due,
    plan_record.currency
  )
  returning id into period_id;

  return period_id;
end;
$$;

revoke all
  on function public.wm_save_maintenance_plan(
    uuid, text, integer, date, text, text, timestamptz
  )
  from public, anon;

grant execute
  on function public.wm_save_maintenance_plan(
    uuid, text, integer, date, text, text, timestamptz
  )
  to authenticated;

revoke all
  on function public.wm_prepare_maintenance_billing_period(
    uuid, date, integer
  )
  from public, anon;

grant execute
  on function public.wm_prepare_maintenance_billing_period(
    uuid, date, integer
  )
  to authenticated;

commit;