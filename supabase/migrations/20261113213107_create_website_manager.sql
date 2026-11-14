begin;

create table public.wm_websites (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id),
  name text not null check (length(btrim(name)) between 1 and 120),
  site_url text not null,
  monthly_allowance_minutes integer not null
    check (monthly_allowance_minutes >= 0),
  unique (organization_id, site_url)
);

create table public.wm_website_members (
  website_id uuid not null references public.wm_websites(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  primary key (website_id, user_id)
);

create table public.wm_requests (
  id uuid primary key default gen_random_uuid(),
  website_id uuid not null references public.wm_websites(id),
  submitted_by uuid default auth.uid() references auth.users(id) on delete set null,
  kind text not null check (kind in ('bug', 'change')),
  title text not null check (length(btrim(title)) between 1 and 160),
  description text not null check (length(btrim(description)) between 1 and 5000),
  page_url text check (length(page_url) <= 2048),
  status text not null default 'received' check (
    status in ('received', 'in_progress', 'waiting_on_client', 'ready_for_review', 'live')
  ),
  created_at timestamptz not null default now()
);

create table public.wm_request_updates (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.wm_requests(id),
  author_id uuid default auth.uid() references auth.users(id) on delete set null,
  body text not null check (length(btrim(body)) between 1 and 5000),
  created_at timestamptz not null default now()
);

create table public.wm_time_entries (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.wm_requests(id),
  logged_by uuid default auth.uid() references auth.users(id) on delete set null,
  worked_on date not null,
  minutes integer not null check (minutes between 1 and 1440)
);

create index wm_requests_website_created_idx
  on public.wm_requests (website_id, created_at desc);

create index wm_request_updates_request_created_idx
  on public.wm_request_updates (request_id, created_at);

create index wm_time_entries_request_date_idx
  on public.wm_time_entries (request_id, worked_on);

-- Keep the authorization helper outside the public API schema.
create schema if not exists website_manager_private;
grant usage on schema website_manager_private to authenticated;

create function website_manager_private.can_manage_website(target_website_id uuid)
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
      and member.role in ('owner', 'admin')
  );
$$;

revoke all on function website_manager_private.can_manage_website(uuid)
  from public, anon, authenticated;
grant execute on function website_manager_private.can_manage_website(uuid)
  to authenticated;

alter table public.wm_websites enable row level security;
alter table public.wm_website_members enable row level security;
alter table public.wm_requests enable row level security;
alter table public.wm_request_updates enable row level security;
alter table public.wm_time_entries enable row level security;

revoke all on
  public.wm_websites,
  public.wm_website_members,
  public.wm_requests,
  public.wm_request_updates,
  public.wm_time_entries
from public, anon, authenticated;

grant select on
  public.wm_websites,
  public.wm_website_members,
  public.wm_requests,
  public.wm_request_updates,
  public.wm_time_entries
to authenticated;

grant insert (website_id, kind, title, description, page_url),
      update (status)
on public.wm_requests to authenticated;

grant insert (request_id, body)
on public.wm_request_updates to authenticated;

grant insert (request_id, worked_on, minutes)
on public.wm_time_entries to authenticated;

create policy "Read own website assignments"
on public.wm_website_members for select to authenticated
using (user_id = (select auth.uid()));

create policy "Read assigned or managed websites"
on public.wm_websites for select to authenticated
using (
  website_manager_private.can_manage_website(id)
  or exists (
    select 1
    from public.wm_website_members as assignment
    where assignment.website_id = wm_websites.id
      and assignment.user_id = (select auth.uid())
  )
);

create policy "Read requests for accessible websites"
on public.wm_requests for select to authenticated
using (
  exists (select 1 from public.wm_websites where id = wm_requests.website_id)
);

create policy "Submit requests for accessible websites"
on public.wm_requests for insert to authenticated
with check (
  submitted_by = (select auth.uid())
  and status = 'received'
  and exists (select 1 from public.wm_websites where id = wm_requests.website_id)
);

create policy "Managers can change request status"
on public.wm_requests for update to authenticated
using (website_manager_private.can_manage_website(website_id))
with check (website_manager_private.can_manage_website(website_id));

create policy "Read updates for accessible requests"
on public.wm_request_updates for select to authenticated
using (
  exists (select 1 from public.wm_requests where id = wm_request_updates.request_id)
);

create policy "Managers can post request updates"
on public.wm_request_updates for insert to authenticated
with check (
  author_id = (select auth.uid())
  and exists (
    select 1 from public.wm_requests as request
    where request.id = wm_request_updates.request_id
      and website_manager_private.can_manage_website(request.website_id)
  )
);

create policy "Read time entries for accessible requests"
on public.wm_time_entries for select to authenticated
using (
  exists (select 1 from public.wm_requests where id = wm_time_entries.request_id)
);

create policy "Managers can log request time"
on public.wm_time_entries for insert to authenticated
with check (
  logged_by = (select auth.uid())
  and exists (
    select 1 from public.wm_requests as request
    where request.id = wm_time_entries.request_id
      and website_manager_private.can_manage_website(request.website_id)
  )
);

commit;