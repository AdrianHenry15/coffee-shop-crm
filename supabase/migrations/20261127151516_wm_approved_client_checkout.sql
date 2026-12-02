begin;

create function public.wm_reserve_approved_checkout(
  p_id uuid,
  p_website_id uuid,
  p_user_id uuid,
  p_livemode boolean,
  p_price_id text,
  p_amount_cents integer,
  p_currency text,
  p_approval_version timestamptz,
  p_request_body text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  approval public.wm_stripe_enrollment_approvals%rowtype;
  plan public.wm_maintenance_plans%rowtype;
  attempt public.wm_stripe_checkout_attempts%rowtype;
  body jsonb;
begin
  perform 1
  from public.wm_websites
  where id = p_website_id
  for update;

  if not found then
    raise exception 'Website unavailable.'
      using errcode = '42501';
  end if;

  select *
  into approval
  from public.wm_stripe_enrollment_approvals
  where website_id = p_website_id
    and billing_user_id = p_user_id
    and approved
  for update;

  if not found or not exists (
    select 1
    from public.wm_website_members
    where website_id = p_website_id
      and user_id = p_user_id
  ) then
    raise exception 'Enrollment is unavailable to this account.'
      using errcode = '42501';
  end if;

  if p_approval_version is null
     or approval.updated_at <> p_approval_version then
    raise exception 'Enrollment configuration changed. Refresh.'
      using errcode = '40001';
  end if;

  -- V1 never falls back to an immediate charge.
  if approval.first_charge_at <= now() + interval '2 days' then
    raise exception
      'Enrollment must be completed at least two days before the approved billing start.'
      using errcode = '22023';
  end if;

  select *
  into plan
  from public.wm_maintenance_plans
  where website_id = p_website_id
    and status = 'active';

  if not found
     or plan.starts_on > approval.first_charge_on
     or plan.monthly_amount_cents <> p_amount_cents
     or plan.currency <> p_currency then
    raise exception 'Maintenance agreement changed. Refresh.'
      using errcode = '40001';
  end if;

  if p_livemode is null or p_id is null then
    raise exception 'Invalid checkout request.'
      using errcode = '22023';
  end if;

  if exists (
    select 1
    from public.wm_stripe_website_accounts
    where website_id = p_website_id
      and stripe_livemode = p_livemode
  ) then
    raise exception 'This website already has Stripe enrollment.'
      using errcode = '23505';
  end if;

  body := p_request_body::jsonb;

  if body ->> 'client_reference_id' is distinct from p_id::text
     or body #>> '{metadata,source}'
        is distinct from 'tgs_website_manager'
     or body #>> '{metadata,website_id}'
        is distinct from p_website_id::text
     or body #>> '{metadata,billing_user_id}'
        is distinct from p_user_id::text
     or body #>> '{metadata,checkout_attempt_id}'
        is distinct from p_id::text
     or body #>> '{line_items,0,price}'
        is distinct from p_price_id
     or (body #>> '{subscription_data,trial_end}')::bigint
        is distinct from extract(
          epoch from approval.first_charge_at
        )::bigint then
    raise exception 'Checkout configuration mismatch.'
      using errcode = '23514';
  end if;

  select *
  into attempt
  from public.wm_stripe_checkout_attempts
  where website_id = p_website_id
    and stripe_livemode = p_livemode
    and status in ('creating', 'open', 'completed')
  for update;

  if found then
    if attempt.billing_user_id <> p_user_id
       or attempt.stripe_price_id <> p_price_id
       or (
         attempt.request_body::jsonb
           #>> '{subscription_data,trial_end}'
       )::bigint is distinct from extract(
         epoch from approval.first_charge_at
       )::bigint then
      raise exception
        'An earlier checkout needs review before enrollment can continue.'
        using errcode = '40001';
    end if;

    return to_jsonb(attempt);
  end if;

  insert into public.wm_stripe_checkout_attempts (
    id,
    website_id,
    billing_user_id,
    stripe_livemode,
    stripe_price_id,
    request_body
  )
  values (
    p_id,
    p_website_id,
    p_user_id,
    p_livemode,
    p_price_id,
    p_request_body
  )
  returning * into attempt;

  return to_jsonb(attempt);
end;
$$;

revoke all
  on function public.wm_reserve_approved_checkout(
    uuid, uuid, uuid, boolean, text, integer,
    text, timestamptz, text
  )
  from public, anon, authenticated;

grant execute
  on function public.wm_reserve_approved_checkout(
    uuid, uuid, uuid, boolean, text, integer,
    text, timestamptz, text
  )
  to service_role;

commit;