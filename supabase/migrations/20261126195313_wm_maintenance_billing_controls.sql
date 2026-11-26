begin;

create function public.wm_void_maintenance_payment(
  p_payment_id uuid,
  p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  period_id uuid;
  payment_record public.wm_maintenance_payments%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Sign in to correct a payment.'
      using errcode = '42501';
  end if;

  if p_reason is null
     or char_length(btrim(p_reason)) not between 1 and 500 then
    raise exception 'Enter a correction reason of up to 500 characters.'
      using errcode = '22023';
  end if;

  select payment.billing_period_id
  into period_id
  from public.wm_maintenance_payments as payment
  join public.wm_maintenance_billing_periods as period
    on period.id = payment.billing_period_id
  where payment.id = p_payment_id
    and website_manager_private.can_manage_website(
      period.website_id
    );

  if not found then
    raise exception 'This payment is unavailable.'
      using errcode = '42501';
  end if;

  -- Use the same period lock as payment recording.
  perform 1
  from public.wm_maintenance_billing_periods
  where id = period_id
  for update;

  select *
  into payment_record
  from public.wm_maintenance_payments
  where id = p_payment_id
  for update;

  if payment_record.source = 'stripe' then
    raise exception
      'Stripe payment corrections must be handled through Stripe.'
      using errcode = '22023';
  end if;

  if payment_record.voided_at is not null then
    return payment_record.id;
  end if;

  update public.wm_maintenance_payments
  set
    voided_at = now(),
    voided_by = auth.uid(),
    void_reason = btrim(p_reason)
  where id = payment_record.id;

  return payment_record.id;
end;
$$;

create function public.wm_maintenance_billing_calendar()
returns table (
  website_id uuid,
  next_billing_on date
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    plan.website_id,
    case
      when plan.status <> 'active' then null::date
      else greatest(
        plan.starts_on,
        (
          date_trunc('month', clock.today::timestamp)
          + case
              when extract(day from clock.today) = 1
                then interval '0 months'
              else interval '1 month'
            end
        )::date
      )
    end
  from public.wm_maintenance_plans as plan
  join public.wm_websites as website
    on website.id = plan.website_id
  join public.organizations as organization
    on organization.id = website.organization_id
  cross join lateral (
    select (
      now() at time zone coalesce(
        organization.timezone,
        'America/New_York'
      )
    )::date as today
  ) as clock
  where auth.uid() is not null
    and (
      website_manager_private.can_manage_website(plan.website_id)
      or exists (
        select 1
        from public.wm_website_members as member
        where member.website_id = plan.website_id
          and member.user_id = auth.uid()
      )
    );
$$;

revoke all
  on function public.wm_void_maintenance_payment(uuid, text)
  from public, anon;

grant execute
  on function public.wm_void_maintenance_payment(uuid, text)
  to authenticated;

revoke all
  on function public.wm_maintenance_billing_calendar()
  from public, anon;

grant execute
  on function public.wm_maintenance_billing_calendar()
  to authenticated;

commit;