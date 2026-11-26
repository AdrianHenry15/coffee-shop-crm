begin;

create table public.wm_releases (
  id uuid primary key default gen_random_uuid(),

  website_id uuid not null
    references public.wm_websites(id)
    on delete cascade,

  title text not null
    check (char_length(btrim(title)) between 1 and 160),

  summary text not null
    check (char_length(btrim(summary)) between 1 and 5000),

  live_url text not null
    check (
      char_length(live_url) <= 2048
      and live_url ~* '^https?://[^[:space:]]+$'
    ),

  -- Publication date displayed in the release history.
  published_on date,

  -- When the record was published in Website Manager.
  published_at timestamptz,

  status text not null default 'draft'
    check (status in ('draft', 'published')),

  client_visible boolean not null default true,

  -- Vercel integration will populate verified deployment records later.
  source text not null default 'manual'
    check (source in ('manual', 'vercel')),

  vercel_deployment_id text unique,

  created_by uuid default auth.uid()
    references auth.users(id)
    on delete set null,

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint wm_release_publication_state check (
    (
      status = 'draft'
      and published_at is null
    )
    or
    (
      status = 'published'
      and published_on is not null
      and published_at is not null
    )
  ),

  constraint wm_release_source_reference check (
    (
      source = 'manual'
      and vercel_deployment_id is null
    )
    or
    (
      source = 'vercel'
      and vercel_deployment_id is not null
      and char_length(btrim(vercel_deployment_id)) > 0
    )
  )
);

create index wm_releases_website_history_idx
  on public.wm_releases (
    website_id,
    published_on desc,
    created_at desc
  );

create function website_manager_private.prepare_release()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    -- Move a release by creating a new record for the correct website.
    if new.website_id is distinct from old.website_id then
      raise exception 'A release cannot be moved to another website.'
        using errcode = '23514';
    end if;

    if new.source is distinct from old.source
       or new.vercel_deployment_id
          is distinct from old.vercel_deployment_id then
      raise exception 'A release source cannot be changed.'
        using errcode = '23514';
    end if;

    new.created_by := old.created_by;
    new.created_at := old.created_at;
  end if;

  new.title := btrim(new.title);
  new.summary := btrim(new.summary);
  new.live_url := btrim(new.live_url);
  new.updated_at := now();

  if new.status = 'draft' then
    new.published_at := null;
  elsif tg_op = 'INSERT' then
    new.published_at := now();
  elsif old.status = 'draft' then
    new.published_at := now();
  else
    new.published_at := old.published_at;
  end if;

  return new;
end;
$$;

revoke all
  on function website_manager_private.prepare_release()
  from public;

create trigger prepare_wm_release
before insert or update on public.wm_releases
for each row
execute function website_manager_private.prepare_release();

alter table public.wm_releases enable row level security;

create policy "Managers can read website releases"
on public.wm_releases
for select
to authenticated
using (
  website_manager_private.can_manage_website(website_id)
);

create policy "Clients can read published website releases"
on public.wm_releases
for select
to authenticated
using (
  status = 'published'
  and client_visible
  and published_at <= now()
  and exists (
    select 1
    from public.wm_websites as website
    where website.id = wm_releases.website_id
  )
);

create policy "Managers can create manual releases"
on public.wm_releases
for insert
to authenticated
with check (
  source = 'manual'
  and created_by = auth.uid()
  and website_manager_private.can_manage_website(website_id)
);

create policy "Managers can edit manual releases"
on public.wm_releases
for update
to authenticated
using (
  source = 'manual'
  and website_manager_private.can_manage_website(website_id)
)
with check (
  source = 'manual'
  and website_manager_private.can_manage_website(website_id)
);

revoke all on public.wm_releases from anon, authenticated;

grant select, insert, update
  on public.wm_releases
  to authenticated;

grant all
  on public.wm_releases
  to service_role;

commit;