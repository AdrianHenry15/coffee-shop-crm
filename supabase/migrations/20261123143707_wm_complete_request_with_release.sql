begin;

alter table public.wm_releases
  add constraint wm_releases_id_website_unique
  unique (id, website_id);

create table public.wm_release_requests (
  release_id uuid primary key,
  request_id uuid not null unique,
  website_id uuid not null,

  linked_by uuid
    references auth.users(id)
    on delete set null,

  linked_at timestamptz not null default now(),

  constraint wm_release_requests_release_fkey
    foreign key (release_id, website_id)
    references public.wm_releases(id, website_id)
    on delete cascade,

  constraint wm_release_requests_request_fkey
    foreign key (request_id, website_id)
    references public.wm_requests(id, website_id)
    on delete cascade
);

alter table public.wm_release_requests
  enable row level security;

create policy "Read accessible release request links"
on public.wm_release_requests
for select
to authenticated
using (
  exists (
    select 1
    from public.wm_releases as release
    where release.id = wm_release_requests.release_id
  )
  and exists (
    select 1
    from public.wm_requests as request
    where request.id = wm_release_requests.request_id
  )
);

revoke all
  on public.wm_release_requests
  from anon, authenticated;

grant select
  on public.wm_release_requests
  to authenticated;

grant all
  on public.wm_release_requests
  to service_role;

create function public.wm_complete_request_with_release(
  p_release_id uuid,
  p_request_id uuid,
  p_expected_status text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  release_record public.wm_releases%rowtype;
  request_record public.wm_requests%rowtype;
  existing_link public.wm_release_requests%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Sign in to complete a request.'
      using errcode = '42501';
  end if;

  select *
  into release_record
  from public.wm_releases
  where id = p_release_id
  for update;

  if not found then
    raise exception 'Release unavailable.'
      using errcode = '42501';
  end if;

  if not website_manager_private.can_manage_website(
    release_record.website_id
  ) then
    raise exception 'You cannot manage this website.'
      using errcode = '42501';
  end if;

  if release_record.status <> 'published'
     or not release_record.client_visible
     or release_record.published_at > now() then
    raise exception
      'Publish a client-visible update before completing the request.'
      using errcode = '23514';
  end if;

  select *
  into request_record
  from public.wm_requests
  where id = p_request_id
    and website_id = release_record.website_id
    and deleted_at is null
    and purge_started_at is null
  for update;

  if not found then
    raise exception
      'Choose an active request belonging to this website.'
      using errcode = '23514';
  end if;

  select *
  into existing_link
  from public.wm_release_requests
  where release_id = p_release_id;

  if found then
    if existing_link.request_id <> p_request_id then
      raise exception 'This release already completes another request.'
        using errcode = '23505';
    end if;

    -- A retry of the same completed operation performs no new writes.
    if request_record.status = 'live' then
      return jsonb_build_object(
        'releaseId', p_release_id,
        'requestId', p_request_id,
        'status', 'live',
        'alreadyCompleted', true
      );
    end if;
  end if;

  if p_expected_status is null
     or request_record.status <> p_expected_status then
    raise exception
      'This request changed. Refresh before completing it.'
      using errcode = '40001';
  end if;

  insert into public.wm_release_requests (
    release_id,
    request_id,
    website_id,
    linked_by
  )
  values (
    p_release_id,
    p_request_id,
    release_record.website_id,
    auth.uid()
  )
  on conflict (release_id) do nothing;

  update public.wm_requests
  set status = 'live'
  where id = request_record.id;

  return jsonb_build_object(
    'releaseId', p_release_id,
    'requestId', p_request_id,
    'status', 'live',
    'alreadyCompleted', false
  );
end;
$$;

revoke all
  on function public.wm_complete_request_with_release(
    uuid,
    uuid,
    text
  )
  from public, anon;

grant execute
  on function public.wm_complete_request_with_release(
    uuid,
    uuid,
    text
  )
  to authenticated;

commit;