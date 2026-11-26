begin;

create table public.wm_stripe_invoices (
  stripe_invoice_id text primary key,

  website_id uuid not null,
  stripe_livemode boolean not null,

  stripe_subscription_id text not null,
  stripe_customer_id text not null,

  currency text not null
    check (currency = 'usd'),

  status text not null
    check (
      status in ('open', 'paid', 'uncollectible', 'void')
    ),

  amount_due_cents bigint not null
    check (amount_due_cents >= 0),

  amount_paid_cents bigint not null
    check (amount_paid_cents >= 0),

  amount_remaining_cents bigint not null
    check (amount_remaining_cents >= 0),

  service_period_start timestamptz not null,
  service_period_end timestamptz not null,

  paid_at timestamptz,

  last_event_created bigint not null,
  last_synced_at timestamptz not null default now(),

  constraint wm_stripe_invoice_period_check check (
    service_period_end >= service_period_start
  ),

  constraint wm_stripe_invoice_account_fkey
    foreign key (website_id, stripe_livemode)
    references public.wm_stripe_website_accounts(
      website_id,
      stripe_livemode
    )
    on delete restrict
);

create index wm_stripe_invoice_website_period_idx
  on public.wm_stripe_invoices (
    website_id,
    service_period_start desc
  );

create table public.wm_stripe_invoice_events (
  stripe_event_id text primary key,

  stripe_invoice_id text not null
    references public.wm_stripe_invoices(stripe_invoice_id)
    on delete restrict,

  stripe_event_type text not null,
  stripe_created_at bigint not null,
  received_at timestamptz not null default now()
);

alter table public.wm_stripe_invoices
  enable row level security;

alter table public.wm_stripe_invoice_events
  enable row level security;

create policy "Read accessible Stripe invoices"
on public.wm_stripe_invoices
for select
to authenticated
using (
  website_manager_private.can_manage_website(website_id)
  or (
    stripe_livemode
    and exists (
      select 1
      from public.wm_websites as website
      where website.id = wm_stripe_invoices.website_id
    )
  )
);

revoke all
  on public.wm_stripe_invoices,
     public.wm_stripe_invoice_events
  from public, anon, authenticated;

grant select
  on public.wm_stripe_invoices
  to authenticated;

grant all
  on public.wm_stripe_invoices,
     public.wm_stripe_invoice_events
  to service_role;

create function public.wm_sync_stripe_invoice(
  p_event_id text,
  p_event_type text,
  p_event_created bigint,
  p_invoice jsonb
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  incoming public.wm_stripe_invoices%rowtype;
  existing_invoice public.wm_stripe_invoices%rowtype;
  account public.wm_stripe_website_accounts%rowtype;
  should_update boolean := true;
begin
  incoming := jsonb_populate_record(
    null::public.wm_stripe_invoices,
    p_invoice
  );

  if p_event_id is null
     or p_event_type is null
     or p_event_created is null
     or p_event_created <= 0
     or incoming.stripe_invoice_id is null then
    raise exception 'Invalid Stripe invoice event.'
      using errcode = '22023';
  end if;

  -- Serialize changes to this invoice, including first insertion.
  perform pg_advisory_xact_lock(
    hashtextextended(incoming.stripe_invoice_id, 0)
  );

  if exists (
    select 1
    from public.wm_stripe_invoice_events
    where stripe_event_id = p_event_id
  ) then
    return false;
  end if;

  select *
  into account
  from public.wm_stripe_website_accounts
  where website_id = incoming.website_id
    and stripe_livemode = incoming.stripe_livemode;

  if not found
     or account.stripe_customer_id
       <> incoming.stripe_customer_id
     or account.stripe_subscription_id
       <> incoming.stripe_subscription_id then
    raise exception 'Stripe invoice account mismatch.'
      using errcode = '23514';
  end if;

  select *
  into existing_invoice
  from public.wm_stripe_invoices
  where stripe_invoice_id = incoming.stripe_invoice_id;

  if found then
    if existing_invoice.website_id <> incoming.website_id
       or existing_invoice.stripe_livemode
          is distinct from incoming.stripe_livemode
       or existing_invoice.stripe_subscription_id
          <> incoming.stripe_subscription_id
       or existing_invoice.stripe_customer_id
          <> incoming.stripe_customer_id then
      raise exception 'Stripe invoice identity mismatch.'
        using errcode = '23514';
    end if;

    -- Terminal invoices must not regress to an earlier state.
    if existing_invoice.status in ('paid', 'void')
       and incoming.status <> existing_invoice.status then
      should_update := false;

    elsif p_event_created < existing_invoice.last_event_created
       and not (
         incoming.status = 'paid'
         and existing_invoice.status <> 'paid'
       ) then
      should_update := false;

    elsif p_event_created = existing_invoice.last_event_created
       and existing_invoice.status = 'uncollectible'
       and incoming.status = 'open' then
      should_update := false;
    end if;
  end if;

  if should_update then
    insert into public.wm_stripe_invoices (
      stripe_invoice_id,
      website_id,
      stripe_livemode,
      stripe_subscription_id,
      stripe_customer_id,
      currency,
      status,
      amount_due_cents,
      amount_paid_cents,
      amount_remaining_cents,
      service_period_start,
      service_period_end,
      paid_at,
      last_event_created
    )
    values (
      incoming.stripe_invoice_id,
      incoming.website_id,
      incoming.stripe_livemode,
      incoming.stripe_subscription_id,
      incoming.stripe_customer_id,
      incoming.currency,
      incoming.status,
      incoming.amount_due_cents,
      incoming.amount_paid_cents,
      incoming.amount_remaining_cents,
      incoming.service_period_start,
      incoming.service_period_end,
      incoming.paid_at,
      p_event_created
    )
    on conflict (stripe_invoice_id) do update
    set
      status = excluded.status,
      amount_due_cents = excluded.amount_due_cents,
      amount_paid_cents = excluded.amount_paid_cents,
      amount_remaining_cents = excluded.amount_remaining_cents,
      service_period_start = excluded.service_period_start,
      service_period_end = excluded.service_period_end,
      paid_at = excluded.paid_at,
      last_event_created = greatest(
        wm_stripe_invoices.last_event_created,
        excluded.last_event_created
      ),
      last_synced_at = now();
  end if;

  insert into public.wm_stripe_invoice_events (
    stripe_event_id,
    stripe_invoice_id,
    stripe_event_type,
    stripe_created_at
  )
  values (
    p_event_id,
    incoming.stripe_invoice_id,
    p_event_type,
    p_event_created
  );

  return should_update;
end;
$$;

revoke all
  on function public.wm_sync_stripe_invoice(
    text, text, bigint, jsonb
  )
  from public, anon, authenticated;

grant execute
  on function public.wm_sync_stripe_invoice(
    text, text, bigint, jsonb
  )
  to service_role;

commit;