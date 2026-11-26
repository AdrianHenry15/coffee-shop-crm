begin;

create function public.wm_claim_release_notifications_scoped(
  p_limit integer default 5,
  p_release_id uuid default null
)
returns setof public.wm_notification_outbox
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_limit is null or p_limit < 1 or p_limit > 25 then
    raise exception 'Choose a batch size between 1 and 25.'
      using errcode = '22023';
  end if;

  update public.wm_notification_outbox
  set
    status = 'pending',
    claim_token = null,
    locked_until = null,
    updated_at = now()
  where status = 'processing'
    and locked_until < now()
    and (
      p_release_id is null
      or release_id = p_release_id
    );

  update public.wm_notification_outbox
  set
    status = 'failed',
    last_error_code = case
      when attempts >= 5 then 'attempt_limit'
      else 'retry_window_expired'
    end,
    updated_at = now()
  where status = 'pending'
    and (
      p_release_id is null
      or release_id = p_release_id
    )
    and (
      attempts >= 5
      or first_attempt_at <= now() - interval '23 hours'
    );

  return query
  with candidates as (
    select notification.id
    from public.wm_notification_outbox as notification
    where notification.status = 'pending'
      and notification.event_type = 'release_live'
      and notification.available_at <= now()
      and (
        p_release_id is null
        or notification.release_id = p_release_id
      )
    order by notification.created_at, notification.id
    limit p_limit
    for update skip locked
  )
  update public.wm_notification_outbox as notification
  set
    status = 'processing',
    attempts = notification.attempts + 1,
    claim_token = gen_random_uuid(),
    locked_until = now() + interval '2 minutes',
    updated_at = now()
  from candidates
  where notification.id = candidates.id
  returning notification.*;
end;
$$;

revoke all
  on function public.wm_claim_release_notifications_scoped(integer, uuid)
  from public, anon, authenticated;

grant execute
  on function public.wm_claim_release_notifications_scoped(integer, uuid)
  to service_role;

commit;