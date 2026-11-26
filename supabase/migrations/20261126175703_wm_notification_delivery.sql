begin;

alter table public.wm_notification_outbox
  add column request_body text,
  add column recipient_email text,
  add column first_attempt_at timestamptz;

alter table public.wm_notification_outbox
  add constraint wm_notification_payload_state check (
    (
      request_body is null
      and recipient_email is null
      and first_attempt_at is null
    )
    or
    (
      request_body is not null
      and recipient_email is not null
      and first_attempt_at is not null
    )
  );

create or replace function public.wm_claim_release_notifications(
  p_limit integer default 5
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

  -- Recover work interrupted by a stopped process.
  update public.wm_notification_outbox
  set
    status = 'pending',
    claim_token = null,
    locked_until = null,
    updated_at = now()
  where status = 'processing'
    and locked_until < now();

  -- Do not retry beyond the provider's idempotency window.
  -- Failed records remain available for investigation.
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
  on function public.wm_claim_release_notifications(integer)
  from public, anon, authenticated;

grant execute
  on function public.wm_claim_release_notifications(integer)
  to service_role;

commit;