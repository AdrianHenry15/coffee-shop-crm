begin;

alter table public.wm_notification_outbox
  add column request_id uuid
    references public.wm_requests(id)
    on delete cascade,
  add column request_status text;

alter table public.wm_notification_outbox
  drop constraint wm_notification_event_type_check,
  drop constraint wm_notification_target_check;

alter table public.wm_notification_outbox
  add constraint wm_notification_event_type_check check (
    event_type in (
      'release_live',
      'monthly_recap',
      'request_update',
      'request_reply',
      'request_received',
      'request_created_admin',
      'request_input_needed'
    )
  ),
  add constraint wm_notification_target_check check (
    (
      event_type = 'release_live'
      and release_id is not null
      and recap_id is null
      and update_id is null
      and request_id is null
      and request_status is null
    )
    or
    (
      event_type = 'monthly_recap'
      and recap_id is not null
      and release_id is null
      and update_id is null
      and request_id is null
      and request_status is null
    )
    or
    (
      event_type in ('request_update', 'request_reply')
      and update_id is not null
      and release_id is null
      and recap_id is null
      and request_id is null
      and request_status is null
    )
    or
    (
      event_type in ('request_received', 'request_created_admin')
      and request_id is not null
      and release_id is null
      and recap_id is null
      and update_id is null
      and request_status is null
    )
    or
    (
      event_type = 'request_input_needed'
      and request_id is not null
      and release_id is null
      and recap_id is null
      and update_id is null
      and request_status is not null
      and request_status in (
        'waiting_on_client',
        'ready_for_review'
      )
    )
  );

create index wm_notification_request_idx
  on public.wm_notification_outbox(request_id)
  where request_id is not null;


create function public.wm_submit_request(
  p_request_id uuid,
  p_website_id uuid,
  p_kind text,
  p_title text,
  p_description text,
  p_page_url text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_id uuid := auth.uid();
  saved_request public.wm_requests%rowtype;
  clean_title text := btrim(coalesce(p_title, ''));
  clean_description text := btrim(coalesce(p_description, ''));
  clean_url text := nullif(btrim(coalesce(p_page_url, '')), '');
begin
  if actor_id is null then
    raise exception 'Sign in to submit a request.'
      using errcode = '42501';
  end if;

  if p_request_id is null
     or p_website_id is null
     or p_kind is null
     or p_kind not in ('bug', 'change')
     or char_length(clean_title) not between 1 and 160
     or char_length(clean_description) not between 1 and 5000
     or (
       clean_url is not null
       and (
         char_length(clean_url) > 2048
         or clean_url !~* '^https?://[^[:space:]]+$'
       )
     ) then
    raise exception 'Enter valid request details.'
      using errcode = '22023';
  end if;

  perform 1
  from public.wm_websites as website
  where website.id = p_website_id
    and (
      website_manager_private.can_manage_website(website.id)
      or exists (
        select 1
        from public.wm_website_members as member
        where member.website_id = website.id
          and member.user_id = actor_id
      )
    )
  for update;

  if not found then
    raise exception 'This website is unavailable to your account.'
      using errcode = '42501';
  end if;

  select *
  into saved_request
  from public.wm_requests
  where id = p_request_id
  for update;

  if found then
    if saved_request.submitted_by is distinct from actor_id
       or saved_request.website_id <> p_website_id
       or saved_request.kind <> p_kind
       or saved_request.title <> clean_title
       or saved_request.description <> clean_description
       or saved_request.page_url is distinct from clean_url
       or saved_request.deleted_at is not null
       or saved_request.purge_started_at is not null then
      raise exception 'This request ID was already used.'
        using errcode = '40001';
    end if;

    return jsonb_build_object(
      'request', to_jsonb(saved_request),
      'emailStatus', 'queued'
    );
  end if;

  insert into public.wm_requests (
    id,
    website_id,
    submitted_by,
    kind,
    title,
    description,
    page_url
  )
  values (
    p_request_id,
    p_website_id,
    actor_id,
    p_kind,
    clean_title,
    clean_description,
    clean_url
  )
  returning * into saved_request;

  -- The requester intentionally receives their own confirmation.
  insert into public.wm_notification_outbox (
    event_key,
    event_type,
    website_id,
    request_id,
    recipient_id,
    actor_id
  )
  values (
    'wm-request-received/' || saved_request.id::text,
    'request_received',
    p_website_id,
    saved_request.id,
    actor_id,
    actor_id
  )
  on conflict (event_key, recipient_id) do nothing;

  -- Resolve admins from the website's organization.
  -- The requester already has a confirmation, so exclude them here.
  insert into public.wm_notification_outbox (
    event_key,
    event_type,
    website_id,
    request_id,
    recipient_id,
    actor_id
  )
  select
    'wm-request-created-admin/' || saved_request.id::text,
    'request_created_admin',
    p_website_id,
    saved_request.id,
    member.user_id,
    actor_id
  from public.wm_websites as website
  join public.organization_members as member
    on member.organization_id = website.organization_id
  where website.id = p_website_id
    and member.status = 'active'
    and member.role in ('owner', 'admin')
    and member.user_id <> actor_id
  on conflict (event_key, recipient_id) do nothing;

  return jsonb_build_object(
    'request', to_jsonb(saved_request),
    'emailStatus', 'queued'
  );
end;
$$;


create function public.wm_change_request_status(
  p_request_id uuid,
  p_expected_status text,
  p_status text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_id uuid := auth.uid();
  saved_request public.wm_requests%rowtype;
  queued_count integer := 0;
begin
  if actor_id is null then
    raise exception 'Sign in to change a request status.'
      using errcode = '42501';
  end if;

  if p_request_id is null
     or p_expected_status is null
     or p_status is null
     or p_expected_status not in (
       'received', 'in_progress', 'waiting_on_client',
       'ready_for_review', 'scheduled', 'live'
     )
     or p_status not in (
       'received', 'in_progress', 'waiting_on_client',
       'ready_for_review', 'scheduled', 'live'
     ) then
    raise exception 'Choose a valid request and status.'
      using errcode = '22023';
  end if;

  select request.*
  into saved_request
  from public.wm_requests as request
  where request.id = p_request_id
    and request.deleted_at is null
    and request.purge_started_at is null
    and website_manager_private.can_manage_website(
      request.website_id
    )
  for update;

  if not found then
    raise exception 'This request is unavailable to your account.'
      using errcode = '42501';
  end if;

  if saved_request.status <> p_expected_status then
    raise exception 'This request changed. Refresh before updating its status.'
      using errcode = '40001';
  end if;

  if saved_request.status = p_status then
    return jsonb_build_object(
      'request', to_jsonb(saved_request),
      'emailStatus', 'skipped'
    );
  end if;

  update public.wm_requests
  set status = p_status
  where id = p_request_id
  returning * into saved_request;

  -- Retire pending notices about an earlier status.
  -- A notice already being delivered cannot always be recalled.
  update public.wm_notification_outbox
  set
    status = 'skipped',
    last_error_code = 'superseded_request_status',
    updated_at = now()
  where request_id = p_request_id
    and event_type = 'request_input_needed'
    and status = 'pending';

  if p_status in ('waiting_on_client', 'ready_for_review') then
    insert into public.wm_notification_outbox (
      event_key,
      event_type,
      website_id,
      request_id,
      request_status,
      recipient_id,
      actor_id
    )
    select
      'wm-request-input/' || gen_random_uuid()::text,
      'request_input_needed',
      saved_request.website_id,
      saved_request.id,
      p_status,
      member.user_id,
      actor_id
    from public.wm_website_members as member
    where member.website_id = saved_request.website_id
      and member.user_id = saved_request.submitted_by
      and member.user_id <> actor_id;

    get diagnostics queued_count = row_count;
  end if;

  return jsonb_build_object(
    'request', to_jsonb(saved_request),
    'emailStatus',
      case when queued_count > 0 then 'queued' else 'skipped' end
  );
end;
$$;

revoke all
  on function public.wm_submit_request(
    uuid, uuid, text, text, text, text
  )
  from public, anon, authenticated;

grant execute
  on function public.wm_submit_request(
    uuid, uuid, text, text, text, text
  )
  to authenticated;

revoke all
  on function public.wm_change_request_status(uuid, text, text)
  from public, anon, authenticated;

grant execute
  on function public.wm_change_request_status(uuid, text, text)
  to authenticated;

commit;