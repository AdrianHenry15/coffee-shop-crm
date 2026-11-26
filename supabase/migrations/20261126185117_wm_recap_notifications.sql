begin;

alter table public.wm_notification_outbox
  alter column release_id drop not null;

alter table public.wm_notification_outbox
  add column recap_id uuid
    references public.wm_monthly_recaps(id)
    on delete cascade;

alter table public.wm_notification_outbox
  drop constraint wm_notification_outbox_event_type_check;

alter table public.wm_notification_outbox
  add constraint wm_notification_event_type_check
  check (
    event_type in ('release_live', 'monthly_recap')
  );

alter table public.wm_notification_outbox
  add constraint wm_notification_target_check
  check (
    (
      event_type = 'release_live'
      and release_id is not null
      and recap_id is null
    )
    or
    (
      event_type = 'monthly_recap'
      and recap_id is not null
      and release_id is null
    )
  );

create function website_manager_private.queue_recap_notification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status <> 'published' then
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if old.status = 'published' then
      return new;
    end if;
  end if;

  insert into public.wm_notification_outbox (
    event_key,
    event_type,
    website_id,
    recap_id,
    recipient_id,
    actor_id
  )
  select
    'wm-monthly-recap/' || new.id::text,
    'monthly_recap',
    new.website_id,
    new.id,
    member.user_id,
    auth.uid()
  from public.wm_website_members as member
  where member.website_id = new.website_id
    and member.user_id is distinct from auth.uid()
  on conflict (event_key, recipient_id) do nothing;

  return new;
end;
$$;

revoke all
  on function website_manager_private.queue_recap_notification()
  from public, anon, authenticated;

create trigger queue_wm_recap_notification
after insert or update of status
on public.wm_monthly_recaps
for each row
execute function website_manager_private.queue_recap_notification();

-- Preserve the existing RPC interface.
-- A null release ID now claims either supported notification type.
-- A supplied release ID still limits delivery to that release.
create or replace function public.wm_claim_release_notifications_scoped(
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