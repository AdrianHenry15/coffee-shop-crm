begin;

create table public.wm_stripe_checkout_attempts (
  id uuid primary key,

  website_id uuid not null
    references public.wm_websites(id)
    on delete restrict,

  billing_user_id uuid not null
    references auth.users(id)
    on delete restrict,

  stripe_livemode boolean not null default false,

  stripe_price_id text not null,
  request_body text not null,

  stripe_session_id text unique,

  status text not null default 'creating'
    check (
      status in ('creating', 'open', 'completed', 'expired')
    ),

  created_at timestamptz not null default now()
);

create unique index wm_one_current_checkout_per_website_mode
  on public.wm_stripe_checkout_attempts (
    website_id,
    stripe_livemode
  )
  where status in ('creating', 'open', 'completed');

alter table public.wm_stripe_checkout_attempts
  enable row level security;

revoke all
  on public.wm_stripe_checkout_attempts
  from public, anon, authenticated;

grant all
  on public.wm_stripe_checkout_attempts
  to service_role;

create function public.wm_reserve_test_checkout(
  p_id uuid,
  p_website_id uuid,
  p_user_id uuid,
  p_price_id text,
  p_request_body text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  attempt public.wm_stripe_checkout_attempts%rowtype;
begin
  -- This service-only function independently checks the supplied user.
  perform 1
  from public.wm_websites as website
  where website.id = p_website_id
    and exists (
      select 1
      from public.organization_members as member
      where member.organization_id = website.organization_id
        and member.user_id = p_user_id
        and member.status = 'active'
        and member.role in ('owner', 'admin')
    )
  for update;

  if not found then
    raise exception 'Only a website manager can start test checkout.'
      using errcode = '42501';
  end if;

  select *
  into attempt
  from public.wm_stripe_checkout_attempts
  where website_id = p_website_id
    and stripe_livemode = false
    and status in ('creating', 'open', 'completed')
  for update;

  if found then
    if attempt.billing_user_id <> p_user_id then
      raise exception
        'Another manager already started checkout for this website.'
        using errcode = '40001';
    end if;

    return to_jsonb(attempt);
  end if;

  insert into public.wm_stripe_checkout_attempts (
    id,
    website_id,
    billing_user_id,
    stripe_price_id,
    request_body
  )
  values (
    p_id,
    p_website_id,
    p_user_id,
    p_price_id,
    p_request_body
  )
  returning * into attempt;

  return to_jsonb(attempt);
end;
$$;

revoke all
  on function public.wm_reserve_test_checkout(
    uuid, uuid, uuid, text, text
  )
  from public, anon, authenticated;

grant execute
  on function public.wm_reserve_test_checkout(
    uuid, uuid, uuid, text, text
  )
  to service_role;

commit;