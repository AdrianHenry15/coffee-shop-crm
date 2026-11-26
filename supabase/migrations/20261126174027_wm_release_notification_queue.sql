begin;

create table public.wm_notification_outbox (
  id uuid primary key default gen_random_uuid(),

  event_key text not null,
  event_type text not null
    check (event_type in ('release_live')),

  website_id uuid not null
    references public.wm_websites(id)
    on delete cascade,

  release_id uuid not null
    references public.wm_releases(id)
    on delete cascade,

  recipient_id uuid not null
    references auth.users(id)
    on delete cascade,

  actor_id uuid
    references auth.users(id)
    on delete set null,

  status text not null default 'pending'
    check (
      status in (
        'pending',
        'processing',
        'accepted',
        'skipped',
        'failed'
      )
    ),

  attempts integer not null default 0
    check (attempts >= 0),

  available_at timestamptz not null default now(),

  claim_token uuid,
  locked_until timestamptz,

  provider_message_id text,
  last_error_code text
    check (char_length(last_error_code) <= 160),

  accepted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint wm_notification_event_recipient_unique
    unique (event_key, recipient_id),

  constraint wm_notification_processing_lock check (
    (
      status = 'processing'
      and claim_token is not null
      and locked_until is not null
    )
    or
    (
      status <> 'processing'
      and claim_token is null
      and locked_until is null
    )
  )
);

create index wm_notification_pending_idx
  on public.wm_notification_outbox (
    available_at,
    created_at
  )
  where status = 'pending';

create index wm_notification_processing_idx
  on public.wm_notification_outbox (locked_until)
  where status = 'processing';

alter table public.wm_notification_outbox
  enable row level security;

-- Delivery is server-only. Client accounts cannot enqueue,
-- inspect recipient IDs, or alter delivery status.
revoke all
  on public.wm_notification_outbox
  from public, anon, authenticated;

grant all
  on public.wm_notification_outbox
  to service_role;

create function website_manager_private.queue_release_notification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status <> 'published'
     or not new.client_visible then
    return new;
  end if;

  -- Ordinary edits to an already visible release stay quiet.
  if tg_op = 'UPDATE' then
    if old.status = 'published' and old.client_visible then
      return new;
    end if;
  end if;

  insert into public.wm_notification_outbox (
    event_key,
    event_type,
    website_id,
    release_id,
    recipient_id,
    actor_id
  )
  select
    'wm-release-live/' || new.id::text,
    'release_live',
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
  on function website_manager_private.queue_release_notification()
  from public, anon, authenticated;

create trigger queue_wm_release_notification
after insert or update of status, client_visible
on public.wm_releases
for each row
execute function website_manager_private.queue_release_notification();

create function public.wm_claim_release_notifications(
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