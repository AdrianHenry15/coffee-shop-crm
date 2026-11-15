begin;

alter table public.wm_requests
  add column deleted_at timestamptz,
  add column deleted_by uuid references auth.users(id) on delete set null,
  add column purge_started_at timestamptz;

create function website_manager_private.is_website_owner(target_website_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.wm_websites as website
    join public.organization_members as member
      on member.organization_id = website.organization_id
    where website.id = target_website_id
      and member.user_id = (select auth.uid())
      and member.status = 'active'
      and member.role = 'owner'
  );
$$;

revoke all on function website_manager_private.is_website_owner(uuid) from public;
grant execute on function website_manager_private.is_website_owner(uuid)
  to authenticated;

create function public.wm_owned_website_ids()
returns table (website_id uuid)
language sql
stable
security invoker
set search_path = ''
as $$
  select website.id
  from public.wm_websites as website
  where website_manager_private.is_website_owner(website.id);
$$;

revoke all on function public.wm_owned_website_ids() from public;
grant execute on function public.wm_owned_website_ids() to authenticated;

-- Existing website access rules still apply to this request.
create policy "Limit who can read trashed requests"
on public.wm_requests as restrictive for select to authenticated
using (
  deleted_at is null
  or website_manager_private.is_website_owner(website_id)
  or (
    purge_started_at is null
    and submitted_by = (select auth.uid())
    and deleted_by = (select auth.uid())
  )
);

create policy "Only active requests can change status"
on public.wm_requests as restrictive for update to authenticated
using (deleted_at is null)
with check (deleted_at is null);

create policy "Only active requests can receive updates"
on public.wm_request_updates as restrictive for insert to authenticated
with check (
  exists (
    select 1 from public.wm_requests as request
    where request.id = request_id and request.deleted_at is null
  )
);

create policy "Only active requests can receive time entries"
on public.wm_time_entries as restrictive for insert to authenticated
with check (
  exists (
    select 1 from public.wm_requests as request
    where request.id = request_id and request.deleted_at is null
  )
);

-- Lock the ticket during attachment writes so an upload and Trash action
-- cannot both proceed against the same active request state.
create function website_manager_private.can_attach_request_screenshot(object_name text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform 1
  from public.wm_requests as request
  where request.id::text = split_part(object_name, '/', 1)
    and object_name = request.id::text || '/screenshot'
    and request.deleted_at is null
    and (
      website_manager_private.can_manage_website(request.website_id)
      or (
        request.submitted_by = (select auth.uid())
        and exists (
          select 1
          from public.wm_website_members as member
          where member.website_id = request.website_id
            and member.user_id = (select auth.uid())
        )
      )
    )
  for share;

  return found;
end;
$$;

revoke all on function website_manager_private.can_attach_request_screenshot(text)
  from public;
grant execute on function website_manager_private.can_attach_request_screenshot(text)
  to authenticated;

create policy "Only active requests can receive screenshots"
on storage.objects as restrictive for insert to authenticated
with check (
  bucket_id <> 'wm-request-screenshots'
  or website_manager_private.can_attach_request_screenshot(name)
);

create policy "Owners can remove screenshots during permanent deletion"
on storage.objects for delete to authenticated
using (
  bucket_id = 'wm-request-screenshots'
  and exists (
    select 1
    from public.wm_requests as request
    where storage.objects.name = request.id::text || '/screenshot'
      and request.purge_started_at is not null
      and website_manager_private.is_website_owner(request.website_id)
  )
);

create function public.wm_request_action(
  p_request_id uuid,
  p_action text,
  p_title text default null,
  p_description text default null,
  p_kind text default null,
  p_page_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_id uuid := auth.uid();
  ticket public.wm_requests%rowtype;
  is_owner boolean;
  is_client_submitter boolean;
begin
  if actor_id is null then
    raise exception 'Sign in before modifying a request' using errcode = '42501';
  end if;

  select *
  into ticket
  from public.wm_requests
  where id = p_request_id
  for update;

  if not found then
    raise exception 'Request not found or access denied' using errcode = '42501';
  end if;

  is_owner := website_manager_private.is_website_owner(ticket.website_id);
  is_client_submitter := ticket.submitted_by is not distinct from actor_id
    and exists (
      select 1
      from public.wm_website_members as member
      where member.website_id = ticket.website_id
        and member.user_id = actor_id
    );

  if not (is_owner or is_client_submitter) then
    raise exception 'Request not found or access denied' using errcode = '42501';
  end if;

  case p_action
    when 'edit' then
      if ticket.deleted_at is not null or ticket.status <> 'received' then
        raise exception 'Only Received requests outside Trash can be edited';
      end if;

      update public.wm_requests
      set title = btrim(p_title),
          description = btrim(p_description),
          kind = p_kind,
          page_url = nullif(btrim(p_page_url), '')
      where id = ticket.id
      returning * into ticket;

    when 'trash' then
      if ticket.deleted_at is not null
         or (not is_owner and ticket.status <> 'received') then
        raise exception 'This request cannot be moved to Trash';
      end if;

      update public.wm_requests
      set deleted_at = now(), deleted_by = actor_id
      where id = ticket.id
      returning * into ticket;

    when 'restore' then
      if ticket.deleted_at is null
         or ticket.purge_started_at is not null
         or (not is_owner and ticket.deleted_by is distinct from actor_id) then
        raise exception 'This request cannot be restored';
      end if;

      update public.wm_requests
      set deleted_at = null, deleted_by = null
      where id = ticket.id
      returning * into ticket;

    when 'begin_purge' then
      if not is_owner or ticket.deleted_at is null then
        raise exception 'Only an owner can permanently delete a trashed request'
          using errcode = '42501';
      end if;

      update public.wm_requests
      set purge_started_at = coalesce(purge_started_at, now())
      where id = ticket.id
      returning * into ticket;

    when 'finish_purge' then
      if not is_owner or ticket.purge_started_at is null then
        raise exception 'Permanent deletion must be started by an owner'
          using errcode = '42501';
      end if;

      if exists (
        select 1 from storage.objects
        where bucket_id = 'wm-request-screenshots'
          and name = ticket.id::text || '/screenshot'
      ) then
        raise exception 'The screenshot still exists. Retry permanent deletion.';
      end if;

      delete from public.wm_time_entries where request_id = ticket.id;
      delete from public.wm_request_updates where request_id = ticket.id;
      delete from public.wm_requests where id = ticket.id;

      return null;

    else
      raise exception 'Unknown request action' using errcode = '22023';
  end case;

  return to_jsonb(ticket);
end;
$$;

revoke all on function public.wm_request_action(uuid, text, text, text, text, text)
  from public;
grant execute on function public.wm_request_action(uuid, text, text, text, text, text)
  to authenticated;

commit;