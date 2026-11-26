begin;

create table public.wm_stripe_website_accounts (
  website_id uuid not null
    references public.wm_websites(id)
    on delete restrict,

  stripe_livemode boolean not null,

  stripe_customer_id text not null,
  stripe_subscription_id text not null unique,

  billing_user_id uuid
    references auth.users(id)
    on delete set null,

  checkout_attempt_id uuid not null unique
    references public.wm_stripe_checkout_attempts(id)
    on delete restrict,

  linked_at timestamptz not null default now(),

  primary key (website_id, stripe_livemode)
);

alter table public.wm_stripe_website_accounts
  enable row level security;

revoke all
  on public.wm_stripe_website_accounts
  from public, anon, authenticated;

grant all
  on public.wm_stripe_website_accounts
  to service_role;

create function public.wm_bind_stripe_checkout(
  p_attempt_id uuid,
  p_session_id text,
  p_customer_id text,
  p_subscription_id text,
  p_livemode boolean
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  attempt public.wm_stripe_checkout_attempts%rowtype;
  account public.wm_stripe_website_accounts%rowtype;
begin
  select *
  into attempt
  from public.wm_stripe_checkout_attempts
  where id = p_attempt_id;

  if not found then
    raise exception 'Checkout attempt unavailable.'
      using errcode = '23503';
  end if;

  -- Match the checkout reservation lock order.
  perform 1
  from public.wm_websites
  where id = attempt.website_id
  for update;

  select *
  into attempt
  from public.wm_stripe_checkout_attempts
  where id = p_attempt_id
  for update;

  if attempt.stripe_livemode is distinct from p_livemode then
    raise exception 'Checkout mode mismatch.'
      using errcode = '23514';
  end if;

  if attempt.stripe_session_id is not null
     and attempt.stripe_session_id <> p_session_id then
    raise exception 'Checkout session mismatch.'
      using errcode = '23514';
  end if;

  if p_session_id is null
     or p_customer_id is null
     or p_subscription_id is null then
    raise exception 'Checkout identifiers are required.'
      using errcode = '22023';
  end if;

  insert into public.wm_stripe_website_accounts (
    website_id,
    stripe_livemode,
    stripe_customer_id,
    stripe_subscription_id,
    billing_user_id,
    checkout_attempt_id
  )
  values (
    attempt.website_id,
    p_livemode,
    p_customer_id,
    p_subscription_id,
    attempt.billing_user_id,
    attempt.id
  )
  on conflict (website_id, stripe_livemode) do nothing;

  select *
  into account
  from public.wm_stripe_website_accounts
  where website_id = attempt.website_id
    and stripe_livemode = p_livemode
  for update;

  if account.checkout_attempt_id <> attempt.id
     or account.stripe_customer_id <> p_customer_id
     or account.stripe_subscription_id <> p_subscription_id
     or account.billing_user_id
        is distinct from attempt.billing_user_id then
    raise exception
      'This website already has a different Stripe account binding.'
      using errcode = '23505';
  end if;

  update public.wm_stripe_checkout_attempts
  set
    stripe_session_id = p_session_id,
    status = 'completed'
  where id = attempt.id;

  return attempt.id;
end;
$$;

revoke all
  on function public.wm_bind_stripe_checkout(
    uuid, text, text, text, boolean
  )
  from public, anon, authenticated;

grant execute
  on function public.wm_bind_stripe_checkout(
    uuid, text, text, text, boolean
  )
  to service_role;

commit;