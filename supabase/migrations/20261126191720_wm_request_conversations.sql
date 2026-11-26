begin;

alter table public.wm_request_updates
  add column author_kind text not null default 'team'
    check (author_kind in ('team', 'client'));

-- Message creation now goes through the checked RPC below.
revoke insert, update, delete
  on public.wm_request_updates
  from anon, authenticated;

alter table public.wm_notification_outbox
  add column update_id uuid
    references public.wm_request_updates(id)
    on delete cascade;

alter table public.wm_notification_outbox
  drop constraint wm_notification_event_type_check;

alter table public.wm_notification_outbox
  add constraint wm_notification_event_type_check check (
    event_type in (
      'release_live',
      'monthly_recap',
      'request_update',
      'request_reply'
    )
  );

alter table public.wm_notification_outbox
  drop constraint wm_notification_target_check;

alter table public.wm_notification_outbox
  add constraint wm_notification_target_check check (
    (
      event_type = 'release_live'
      and release_id is not null
      and recap_id is null
      and update_id is null
    )
    or
    (
      event_type = 'monthly_recap'
      and recap_id is not null
      and release_id is null
      and update_id is null
    )
    or
    (
      event_type in ('request_update', 'request_reply')
      and update_id is not null
      and release_id is null
      and recap_id is null
    )
  );

create function website_manager_private.queue_request_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  request_record public.wm_requests%rowtype;
  request_organization_id uuid;
begin
  -- Do not send notifications for service-role seed inserts.
  if auth.uid() is null then
    return new;
  end if;

  select *
  into request_record
  from public.wm_requests
  where id = new.request_id;

  if not found then
    return new;
  end if;

  if new.author_kind = 'team' then
    insert into public.wm_notification_outbox (
      event_key,
      event_type,
      website_id,
      update_id,
      recipient_id,
      actor_id
    )
    select
      'wm-request-message/' || new.id::text,
      'request_update',
      request_record.website_id,
      new.id,
      member.user_id,
      new.author_id
    from public.wm_website_members as member
    where member.website_id = request_record.website_id
      and member.user_id = request_record.submitted_by
      and member.user_id is distinct from new.author_id
    on conflict (event_key, recipient_id) do nothing;
  else
    select organization_id
    into request_organization_id
    from public.wm_websites
    where id = request_record.website_id;

    insert into public.wm_notification_outbox (
      event_key,
      event_type,
      website_id,
      update_id,
      recipient_id,
      actor_id
    )
    select
      'wm-request-message/' || new.id::text,
      'request_reply',
      request_record.website_id,
      new.id,
      member.user_id,
      new.author_id
    from public.organization_members as member
    where member.organization_id = request_organization_id
      and member.status = 'active'
      and member.role in ('owner', 'admin')
      and member.user_id is distinct from new.author_id
    on conflict (event_key, recipient_id) do nothing;
  end if;

  return new;
end;
$$;

revoke all
  on function website_manager_private.queue_request_message()
  from public, anon, authenticated;

create trigger queue_wm_request_message
after insert on public.wm_request_updates
for each row
execute function website_manager_private.queue_request_message();

create function public.wm_post_request_message(
  p_request_id uuid,
  p_message_id uuid,
  p_body text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  request_record public.wm_requests%rowtype;
  saved_message public.wm_request_updates%rowtype;
  message_body text;
  manager boolean;
begin
  if auth.uid() is null then
    raise exception 'Sign in to post a message.'
      using errcode = '42501';
  end if;

  message_body := btrim(p_body);

  if p_message_id is null
     or p_request_id is null
     or message_body is null
     or char_length(message_body) not between 1 and 5000 then
    raise exception 'Enter a message of up to 5,000 characters.'
      using errcode = '22023';
  end if;

  select request.*
  into request_record
  from public.wm_requests as request
  where request.id = p_request_id
    and request.deleted_at is null
    and request.purge_started_at is null
    and (
      website_manager_private.can_manage_website(
        request.website_id
      )
      or exists (
        select 1
        from public.wm_website_members as member
        where member.website_id = request.website_id
          and member.user_id = auth.uid()
      )
    )
  for update;

  if not found then
    raise exception 'This request is unavailable to your account.'
      using errcode = '42501';
  end if;

  manager := website_manager_private.can_manage_website(
    request_record.website_id
  );

  select *
  into saved_message
  from public.wm_request_updates
  where id = p_message_id;

  if found then
    if saved_message.request_id <> p_request_id
       or saved_message.author_id is distinct from auth.uid()
       or saved_message.body <> message_body then
      raise exception 'This message ID was already used.'
        using errcode = '40001';
    end if;

    return jsonb_build_object(
      'update', to_jsonb(saved_message),
      'created', false
    );
  end if;

  insert into public.wm_request_updates (
    id,
    request_id,
    author_id,
    author_kind,
    body
  )
  values (
    p_message_id,
    p_request_id,
    auth.uid(),
    case when manager then 'team' else 'client' end,
    message_body
  )
  returning * into saved_message;

  return jsonb_build_object(
    'update', to_jsonb(saved_message),
    'created', true
  );
end;
$$;

revoke all
  on function public.wm_post_request_message(uuid, uuid, text)
  from public, anon;

grant execute
  on function public.wm_post_request_message(uuid, uuid, text)
  to authenticated;

commit;