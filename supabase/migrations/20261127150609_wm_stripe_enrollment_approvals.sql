begin;

create table public.wm_stripe_enrollment_approvals (
  website_id uuid primary key
    references public.wm_websites(id)
    on delete restrict,

  billing_user_id uuid
    references auth.users(id)
    on delete set null,

  first_charge_on date not null
    check (extract(day from first_charge_on) = 1),

  billing_timezone text not null,
  first_charge_at timestamptz not null,

  previous_provider text not null
    check (previous_provider in ('square', 'manual')),

  outside_paid_through date,

  recurring_collection_stopped boolean not null default false,
  approved boolean not null default false,

  approved_by uuid
    references auth.users(id)
    on delete set null,

  approved_at timestamptz,

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint wm_enrollment_coverage_check check (
    outside_paid_through is null
    or outside_paid_through < first_charge_on
  ),

  constraint wm_enrollment_square_check check (
    not approved
    or previous_provider <> 'square'
    or (
      outside_paid_through is not null
      and recurring_collection_stopped
    )
  )
);

alter table public.wm_stripe_enrollment_approvals
  enable row level security;

create policy "Managers read enrollment approvals"
on public.wm_stripe_enrollment_approvals
for select
to authenticated
using (
  website_manager_private.can_manage_website(website_id)
);

revoke all
  on public.wm_stripe_enrollment_approvals
  from public, anon, authenticated;

grant select
  on public.wm_stripe_enrollment_approvals
  to authenticated;

grant all
  on public.wm_stripe_enrollment_approvals
  to service_role;

create function public.wm_website_billing_candidates(
  p_website_id uuid
)
returns table (
  user_id uuid,
  email text,
  display_name text
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null
     or not website_manager_private.can_manage_website(
       p_website_id
     ) then
    raise exception 'You cannot manage this website.'
      using errcode = '42501';
  end if;

  return query
  select
    account.id,
    account.email::text,
    coalesce(
      nullif(account.raw_user_meta_data ->> 'full_name', ''),
      account.email
    )::text
  from public.wm_website_members as member
  join auth.users as account
    on account.id = member.user_id
  where member.website_id = p_website_id
    and account.email is not null
  order by account.email;
end;
$$;

create function public.wm_save_stripe_enrollment_approval(
  p_website_id uuid,
  p_billing_user_id uuid,
  p_first_charge_on date,
  p_previous_provider text,
  p_outside_paid_through date,
  p_recurring_collection_stopped boolean,
  p_approved boolean,
  p_expected_updated_at timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  existing public.wm_stripe_enrollment_approvals%rowtype;
  saved public.wm_stripe_enrollment_approvals%rowtype;
  organization_timezone text;
begin
  if auth.uid() is null then
    raise exception 'Sign in to configure enrollment.'
      using errcode = '42501';
  end if;

  select coalesce(
    organization.timezone,
    'America/New_York'
  )
  into organization_timezone
  from public.wm_websites as website
  join public.organizations as organization
    on organization.id = website.organization_id
  where website.id = p_website_id
    and website_manager_private.can_manage_website(website.id)
  for update of website;

  if not found then
    raise exception 'You cannot manage this website.'
      using errcode = '42501';
  end if;

  if p_first_charge_on is null
     or extract(day from p_first_charge_on) <> 1
     or p_previous_provider is null
     or p_previous_provider not in ('square', 'manual')
     or p_recurring_collection_stopped is null
     or p_approved is null then
    raise exception 'Enter valid enrollment details.'
      using errcode = '22023';
  end if;

  if not exists (
    select 1
    from public.wm_website_members
    where website_id = p_website_id
      and user_id = p_billing_user_id
  ) then
    raise exception 'Choose a billing contact assigned to this website.'
      using errcode = '22023';
  end if;

  if p_outside_paid_through >= p_first_charge_on then
    raise exception
      'Stripe billing must start after the outside paid-through date.'
      using errcode = '22023';
  end if;

  if p_approved
     and p_previous_provider = 'square'
     and (
       p_outside_paid_through is null
       or not p_recurring_collection_stopped
     ) then
    raise exception
      'Confirm Square coverage and stop its recurring collection before approving enrollment.'
      using errcode = '22023';
  end if;

  if p_approved and not exists (
    select 1
    from public.wm_maintenance_plans
    where website_id = p_website_id
      and status = 'active'
      and starts_on <= p_first_charge_on
  ) then
    raise exception
      'Configure an active maintenance agreement before approving enrollment.'
      using errcode = '22023';
  end if;

  if exists (
    select 1
    from public.wm_stripe_website_accounts
    where website_id = p_website_id
      and stripe_livemode
  ) then
    raise exception
      'This website already has live Stripe enrollment. Manage the existing subscription instead.'
      using errcode = '22023';
  end if;

  select *
  into existing
  from public.wm_stripe_enrollment_approvals
  where website_id = p_website_id
  for update;

  if found then
    if p_expected_updated_at is null
       or existing.updated_at <> p_expected_updated_at then
      raise exception 'Enrollment details changed. Refresh before saving.'
        using errcode = '40001';
    end if;
  elsif p_expected_updated_at is not null then
    raise exception 'Enrollment details changed. Refresh before saving.'
      using errcode = '40001';
  end if;

  insert into public.wm_stripe_enrollment_approvals (
    website_id,
    billing_user_id,
    first_charge_on,
    billing_timezone,
    first_charge_at,
    previous_provider,
    outside_paid_through,
    recurring_collection_stopped,
    approved,
    approved_by,
    approved_at
  )
  values (
    p_website_id,
    p_billing_user_id,
    p_first_charge_on,
    organization_timezone,
    p_first_charge_on::timestamp
      at time zone organization_timezone,
    p_previous_provider,
    p_outside_paid_through,
    p_recurring_collection_stopped,
    p_approved,
    case when p_approved then auth.uid() else null end,
    case when p_approved then now() else null end
  )
  on conflict (website_id) do update
  set
    billing_user_id = excluded.billing_user_id,
    first_charge_on = excluded.first_charge_on,
    billing_timezone = excluded.billing_timezone,
    first_charge_at = excluded.first_charge_at,
    previous_provider = excluded.previous_provider,
    outside_paid_through = excluded.outside_paid_through,
    recurring_collection_stopped =
      excluded.recurring_collection_stopped,
    approved = excluded.approved,
    approved_by = excluded.approved_by,
    approved_at = excluded.approved_at,
    updated_at = clock_timestamp()
  returning * into saved;

  return to_jsonb(saved);
end;
$$;

revoke all
  on function public.wm_website_billing_candidates(uuid)
  from public, anon;

grant execute
  on function public.wm_website_billing_candidates(uuid)
  to authenticated;

revoke all
  on function public.wm_save_stripe_enrollment_approval(
    uuid, uuid, date, text, date, boolean, boolean, timestamptz
  )
  from public, anon;

grant execute
  on function public.wm_save_stripe_enrollment_approval(
    uuid, uuid, date, text, date, boolean, boolean, timestamptz
  )
  to authenticated;

commit;