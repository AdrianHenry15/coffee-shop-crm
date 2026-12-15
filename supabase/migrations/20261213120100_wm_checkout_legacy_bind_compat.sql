begin;

-- Preserve the old application's UUID response contract. The guarded
-- finalizer alone decides whether this is a binding or a billing exception.
create function public.wm_bind_stripe_checkout(
  p_attempt_id uuid,
  p_session_id text,
  p_customer_id text,
  p_subscription_id text,
  p_livemode boolean
)
returns uuid
language sql
security definer
set search_path = ''
as $$
  select case public.wm_finalize_stripe_checkout(
    p_attempt_id, p_session_id, p_customer_id, p_subscription_id, p_livemode
  )
    when 'bound' then p_attempt_id
    -- Commit the reconciliation record, but let the old app report failure.
    else null::uuid
  end;
$$;

revoke all on function public.wm_bind_stripe_checkout(uuid,text,text,text,boolean)
  from public, anon, authenticated;
grant execute on function public.wm_bind_stripe_checkout(uuid,text,text,text,boolean)
  to service_role;

commit;
