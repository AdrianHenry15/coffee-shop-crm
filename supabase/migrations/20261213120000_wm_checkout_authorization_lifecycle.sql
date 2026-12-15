begin;

-- Membership identity changes on removal/re-addition, even for the same user.
alter table public.wm_website_members
  add column checkout_membership_version uuid not null default gen_random_uuid();

create function website_manager_private.rotate_checkout_membership_version()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if (new.website_id, new.user_id) is distinct from (old.website_id, old.user_id) then
    new.checkout_membership_version := gen_random_uuid();
  else
    new.checkout_membership_version := old.checkout_membership_version;
  end if;
  return new;
end;
$$;

create trigger wm_checkout_membership_version
before update on public.wm_website_members
for each row execute function website_manager_private.rotate_checkout_membership_version();

alter table public.wm_stripe_checkout_attempts
  add column approval_version timestamptz,
  add column membership_version uuid,
  add column reconciliation_customer_id text,
  add column reconciliation_subscription_id text unique,
  add column reconciliation_required_at timestamptz,
  add constraint wm_checkout_reconciliation_identity check (
    (reconciliation_required_at is null and reconciliation_customer_id is null
      and reconciliation_subscription_id is null)
    or (reconciliation_required_at is not null and reconciliation_customer_id is not null
      and reconciliation_subscription_id is not null and stripe_session_id is not null)
  );

create view public.wm_checkout_authorization
with (security_invoker = true) as
select a.id, a.stripe_livemode, a.stripe_session_id, a.status,
       coalesce(p.approved and p.updated_at = a.approval_version
                and m.checkout_membership_version = a.membership_version, false) as authorized
from public.wm_stripe_checkout_attempts a
left join public.wm_stripe_enrollment_approvals p
  on p.website_id = a.website_id and p.billing_user_id = a.billing_user_id
left join public.wm_website_members m
  on m.website_id = a.website_id and m.user_id = a.billing_user_id;

revoke all on public.wm_checkout_authorization from public, anon, authenticated;
grant select on public.wm_checkout_authorization to service_role;
-- Needed by the security-invoker view. Keep the existing service-only scope.
grant select on public.wm_website_members to service_role;

alter function public.wm_reserve_approved_checkout(uuid,uuid,uuid,boolean,text,integer,text,timestamptz,text)
  rename to wm_reserve_checkout_internal;
revoke all on function public.wm_reserve_checkout_internal(uuid,uuid,uuid,boolean,text,integer,text,timestamptz,text)
  from service_role;

create function public.wm_reserve_approved_checkout(
  p_id uuid, p_website_id uuid, p_user_id uuid, p_livemode boolean,
  p_price_id text, p_amount_cents integer, p_currency text,
  p_approval_version timestamptz, p_request_body text
) returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  member_version uuid;
  attempt public.wm_stripe_checkout_attempts%rowtype;
begin
  perform 1 from public.wm_websites where id = p_website_id for update;

  select checkout_membership_version into member_version
  from public.wm_website_members
  where website_id = p_website_id and user_id = p_user_id
  for share;

  if not found then
    raise exception 'Enrollment is unavailable to this account.' using errcode = '42501';
  end if;

  if exists (
    select 1 from public.wm_stripe_checkout_attempts
    where website_id = p_website_id and stripe_livemode = p_livemode
      and reconciliation_required_at is not null
  ) then
    raise exception 'A billing exception needs reconciliation.' using errcode = '40001';
  end if;

  select * into attempt
  from jsonb_populate_record(null::public.wm_stripe_checkout_attempts,
    public.wm_reserve_checkout_internal(p_id,p_website_id,p_user_id,p_livemode,
      p_price_id,p_amount_cents,p_currency,p_approval_version,p_request_body));

  if attempt.id = p_id and attempt.approval_version is null then
    update public.wm_stripe_checkout_attempts set
      approval_version = p_approval_version, membership_version = member_version
    where id = p_id returning * into attempt;
  elsif attempt.approval_version is distinct from p_approval_version
     or attempt.membership_version is distinct from member_version then
    raise exception 'An earlier checkout needs reconciliation.' using errcode = '40001';
  end if;

  return to_jsonb(attempt);
end;
$$;

revoke all on function public.wm_reserve_approved_checkout(uuid,uuid,uuid,boolean,text,integer,text,timestamptz,text)
  from public, anon, authenticated;
grant execute on function public.wm_reserve_approved_checkout(uuid,uuid,uuid,boolean,text,integer,text,timestamptz,text)
  to service_role;

alter function public.wm_bind_stripe_checkout(uuid,text,text,text,boolean)
  rename to wm_bind_stripe_checkout_internal;
revoke all on function public.wm_bind_stripe_checkout_internal(uuid,text,text,text,boolean)
  from service_role;

create function public.wm_finalize_stripe_checkout(
  p_attempt_id uuid, p_session_id text, p_customer_id text,
  p_subscription_id text, p_livemode boolean
) returns text language plpgsql security definer set search_path = ''
as $$
declare
  attempt public.wm_stripe_checkout_attempts%rowtype;
  member_version uuid;
  approved_version timestamptz;
begin
  select * into strict attempt from public.wm_stripe_checkout_attempts where id = p_attempt_id;
  perform 1 from public.wm_websites where id = attempt.website_id for update;

  select checkout_membership_version into member_version
  from public.wm_website_members
  where website_id = attempt.website_id and user_id = attempt.billing_user_id
  for share;

  select updated_at into approved_version
  from public.wm_stripe_enrollment_approvals
  where website_id = attempt.website_id and billing_user_id = attempt.billing_user_id and approved
  for share;

  select * into strict attempt from public.wm_stripe_checkout_attempts
  where id = p_attempt_id for update;

  if p_session_id is null or p_customer_id is null or p_subscription_id is null
     or attempt.stripe_livemode is distinct from p_livemode
     or (attempt.stripe_session_id is not null and attempt.stripe_session_id <> p_session_id) then
    raise exception 'Checkout identity mismatch.' using errcode = '23514';
  end if;

  -- Confirm exact replay, even after the originally authorized contact leaves.
  if exists (select 1 from public.wm_stripe_website_accounts where checkout_attempt_id = p_attempt_id) then
    perform public.wm_bind_stripe_checkout_internal(p_attempt_id,p_session_id,p_customer_id,p_subscription_id,p_livemode);
    return 'bound';
  end if;

  if attempt.reconciliation_required_at is not null then
    if (attempt.reconciliation_customer_id, attempt.reconciliation_subscription_id)
       is distinct from (p_customer_id, p_subscription_id) then
      raise exception 'Conflicting Checkout reconciliation.' using errcode = '23514';
    end if;
    return 'reconciliation_required';
  end if;

  if attempt.status not in ('creating', 'open')
     or approved_version is null or member_version is null
     or attempt.approval_version is distinct from approved_version
     or attempt.membership_version is distinct from member_version
     or exists (select 1 from public.wm_stripe_website_accounts
       where website_id = attempt.website_id and stripe_livemode = p_livemode) then
    update public.wm_stripe_checkout_attempts set
      stripe_session_id = p_session_id,
      status = case when status = 'expired' then status else 'completed' end,
      reconciliation_customer_id = p_customer_id,
      reconciliation_subscription_id = p_subscription_id,
      reconciliation_required_at = now()
    where id = p_attempt_id;
    return 'reconciliation_required';
  end if;

  perform public.wm_bind_stripe_checkout_internal(p_attempt_id,p_session_id,p_customer_id,p_subscription_id,p_livemode);
  return 'bound';
end;
$$;

revoke all on function public.wm_finalize_stripe_checkout(uuid,text,text,text,boolean)
  from public, anon, authenticated;
grant execute on function public.wm_finalize_stripe_checkout(uuid,text,text,text,boolean)
  to service_role;

commit;
