begin;

create table public.wm_maintenance_plans (
  website_id uuid primary key
    references public.wm_websites(id)
    on delete cascade,

  name text not null
    check (char_length(btrim(name)) between 1 and 160),

  monthly_amount_cents integer not null
    check (monthly_amount_cents > 0),

  currency text not null default 'usd'
    check (currency = 'usd'),

  starts_on date not null
    check (extract(day from starts_on) = 1),

  status text not null default 'active'
    check (status in ('active', 'paused', 'canceled')),

  collection_method text not null default 'external'
    check (collection_method in ('external', 'stripe')),

  agreement_terms text not null default ''
    check (char_length(agreement_terms) <= 5000),

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.wm_maintenance_billing_periods (
  id uuid primary key default gen_random_uuid(),

  website_id uuid not null
    references public.wm_maintenance_plans(website_id)
    on delete restrict,

  report_month date not null
    check (extract(day from report_month) = 1),

  due_on date not null,

  -- Snapshot the agreed charge for this period.
  -- Later plan edits do not change existing charges.
  amount_due_cents integer not null
    check (amount_due_cents > 0),

  currency text not null default 'usd'
    check (currency = 'usd'),

  created_at timestamptz not null default now(),

  unique (website_id, report_month)
);

create table public.wm_maintenance_payments (
  id uuid primary key,

  billing_period_id uuid not null
    references public.wm_maintenance_billing_periods(id)
    on delete restrict,

  kind text not null
    check (kind in ('payment', 'credit')),

  amount_cents integer not null
    check (amount_cents > 0),

  source text not null
    check (
      source in (
        'square',
        'bank_transfer',
        'cash',
        'check',
        'other',
        'credit',
        'stripe'
      )
    ),

  paid_on date not null,

  reference text not null default ''
    check (char_length(reference) <= 160),

  recorded_by uuid
    references auth.users(id)
    on delete set null,

  created_at timestamptz not null default now(),

  voided_at timestamptz,
  voided_by uuid
    references auth.users(id)
    on delete set null,

  void_reason text,

  constraint wm_maintenance_payment_kind_source_check check (
    (kind = 'credit' and source = 'credit')
    or
    (kind = 'payment' and source <> 'credit')
  ),

  constraint wm_maintenance_payment_void_check check (
    (
      voided_at is null
      and voided_by is null
      and void_reason is null
    )
    or
    (
      voided_at is not null
      and char_length(btrim(void_reason)) between 1 and 500
    )
  )
);

create index wm_maintenance_payment_period_idx
  on public.wm_maintenance_payments(billing_period_id)
  where voided_at is null;

alter table public.wm_maintenance_plans
  enable row level security;

alter table public.wm_maintenance_billing_periods
  enable row level security;

alter table public.wm_maintenance_payments
  enable row level security;

create policy "Read accessible maintenance plans"
on public.wm_maintenance_plans
for select
to authenticated
using (
  exists (
    select 1
    from public.wm_websites as website
    where website.id = wm_maintenance_plans.website_id
  )
);

create policy "Read accessible maintenance billing periods"
on public.wm_maintenance_billing_periods
for select
to authenticated
using (
  exists (
    select 1
    from public.wm_websites as website
    where website.id = wm_maintenance_billing_periods.website_id
  )
);

create policy "Read accessible maintenance payments"
on public.wm_maintenance_payments
for select
to authenticated
using (
  exists (
    select 1
    from public.wm_maintenance_billing_periods as period
    where period.id = wm_maintenance_payments.billing_period_id
  )
);

revoke all
  on public.wm_maintenance_plans,
     public.wm_maintenance_billing_periods,
     public.wm_maintenance_payments
  from public, anon, authenticated;

grant select
  on public.wm_maintenance_plans,
     public.wm_maintenance_billing_periods,
     public.wm_maintenance_payments
  to authenticated;

grant all
  on public.wm_maintenance_plans,
     public.wm_maintenance_billing_periods,
     public.wm_maintenance_payments
  to service_role;

create function public.wm_record_maintenance_payment(
  p_payment_id uuid,
  p_billing_period_id uuid,
  p_kind text,
  p_amount_cents integer,
  p_source text,
  p_paid_on date,
  p_reference text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  period_record public.wm_maintenance_billing_periods%rowtype;
  existing_payment public.wm_maintenance_payments%rowtype;
  recorded_total bigint;
  local_today date;
begin
  if auth.uid() is null then
    raise exception 'Sign in to record a payment.'
      using errcode = '42501';
  end if;

  if p_payment_id is null
     or p_amount_cents is null
     or p_amount_cents <= 0
     or p_paid_on is null
     or p_kind is null
     or p_kind not in ('payment', 'credit')
     or p_source is null
     or p_source not in (
       'square',
       'bank_transfer',
       'cash',
       'check',
       'other',
       'credit'
     )
     or char_length(coalesce(p_reference, '')) > 160 then
    raise exception 'Enter valid payment details.'
      using errcode = '22023';
  end if;

  if (p_kind = 'credit') <> (p_source = 'credit') then
    raise exception 'Credits must use the credit source.'
      using errcode = '22023';
  end if;

  select period.*
  into period_record
  from public.wm_maintenance_billing_periods as period
  where period.id = p_billing_period_id
    and website_manager_private.can_manage_website(
      period.website_id
    )
  for update;

  if not found then
    raise exception 'This billing period is unavailable.'
      using errcode = '42501';
  end if;

  select (
    now() at time zone coalesce(
      organization.timezone,
      'America/New_York'
    )
  )::date
  into local_today
  from public.wm_websites as website
  join public.organizations as organization
    on organization.id = website.organization_id
  where website.id = period_record.website_id;

  if p_paid_on > local_today then
    raise exception 'A received payment cannot have a future date.'
      using errcode = '22023';
  end if;

  select *
  into existing_payment
  from public.wm_maintenance_payments
  where id = p_payment_id;

  if found then
    if existing_payment.billing_period_id
         <> p_billing_period_id
       or existing_payment.kind <> p_kind
       or existing_payment.amount_cents <> p_amount_cents
       or existing_payment.source <> p_source
       or existing_payment.paid_on <> p_paid_on
       or existing_payment.reference
         <> btrim(coalesce(p_reference, ''))
       or existing_payment.recorded_by
         is distinct from auth.uid() then
      raise exception 'This payment ID was already used.'
        using errcode = '40001';
    end if;

    return existing_payment.id;
  end if;

  select coalesce(sum(amount_cents), 0)
  into recorded_total
  from public.wm_maintenance_payments
  where billing_period_id = p_billing_period_id
    and voided_at is null;

  if recorded_total + p_amount_cents >
     period_record.amount_due_cents then
    raise exception 'The amount exceeds the remaining balance.'
      using errcode = '22023';
  end if;

  insert into public.wm_maintenance_payments (
    id,
    billing_period_id,
    kind,
    amount_cents,
    source,
    paid_on,
    reference,
    recorded_by
  )
  values (
    p_payment_id,
    p_billing_period_id,
    p_kind,
    p_amount_cents,
    p_source,
    p_paid_on,
    btrim(coalesce(p_reference, '')),
    auth.uid()
  );

  return p_payment_id;
end;
$$;

revoke all
  on function public.wm_record_maintenance_payment(
    uuid, uuid, text, integer, text, date, text
  )
  from public, anon;

grant execute
  on function public.wm_record_maintenance_payment(
    uuid, uuid, text, integer, text, date, text
  )
  to authenticated;

commit;