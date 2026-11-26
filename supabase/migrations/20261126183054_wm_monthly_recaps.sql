begin;

create table public.wm_monthly_recaps (
  id uuid primary key default gen_random_uuid(),

  website_id uuid not null
    references public.wm_websites(id)
    on delete cascade,

  report_month date not null
    check (extract(day from report_month) = 1),

  status text not null default 'draft'
    check (status in ('draft', 'published')),

  completed_items jsonb not null default '[]'::jsonb
    check (jsonb_typeof(completed_items) = 'array'),

  open_items jsonb not null default '[]'::jsonb
    check (jsonb_typeof(open_items) = 'array'),

  release_items jsonb not null default '[]'::jsonb
    check (jsonb_typeof(release_items) = 'array'),

  generated_at timestamptz not null default now(),
  published_at timestamptz,

  unique (website_id, report_month),

  constraint wm_monthly_recap_publication_state check (
    (status = 'draft' and published_at is null)
    or
    (status = 'published' and published_at is not null)
  )
);

alter table public.wm_monthly_recaps
  enable row level security;

create policy "Managers can read website recaps"
on public.wm_monthly_recaps
for select
to authenticated
using (
  website_manager_private.can_manage_website(website_id)
);

create policy "Clients can read published website recaps"
on public.wm_monthly_recaps
for select
to authenticated
using (
  status = 'published'
  and exists (
    select 1
    from public.wm_websites as website
    where website.id = wm_monthly_recaps.website_id
  )
);

revoke all
  on public.wm_monthly_recaps
  from public, anon, authenticated;

grant select
  on public.wm_monthly_recaps
  to authenticated;

grant all
  on public.wm_monthly_recaps
  to service_role;

create function website_manager_private.create_monthly_recap(
  p_website_id uuid,
  p_month date
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  organization_timezone text;
  local_month date;
  next_month date;
  month_end_instant timestamptz;
  completed_snapshot jsonb;
  open_snapshot jsonb;
  release_snapshot jsonb;
  inserted_count integer;
begin
  select organization.timezone
  into organization_timezone
  from public.wm_websites as website
  join public.organizations as organization
    on organization.id = website.organization_id
  where website.id = p_website_id;

  if not found then
    raise exception 'Website unavailable.'
      using errcode = '23503';
  end if;

  organization_timezone :=
    coalesce(organization_timezone, 'America/New_York');

  local_month := date_trunc(
    'month',
    now() at time zone organization_timezone
  )::date;

  if p_month is null
     or extract(day from p_month) <> 1
     or p_month >= local_month then
    raise exception 'Choose a completed calendar month.'
      using errcode = '22023';
  end if;

  next_month := (p_month + interval '1 month')::date;

  month_end_instant :=
    next_month::timestamp at time zone organization_timezone;

  -- Keep the original snapshot when generation runs again.
  if exists (
    select 1
    from public.wm_monthly_recaps
    where website_id = p_website_id
      and report_month = p_month
  ) then
    return 0;
  end if;

  select coalesce(
    jsonb_agg(item order by title, item_id),
    '[]'::jsonb
  )
  into completed_snapshot
  from (
    select
      activity.title,
      activity.id::text as item_id,
      jsonb_build_object(
        'id', activity.id,
        'source', activity.source,
        'title', activity.title,
        'description', activity.description,
        'category', activity.category,
        'requestId', activity.request_id
      ) as item
    from public.wm_activities as activity
    where activity.website_id = p_website_id
      and activity.report_month = p_month
      and activity.client_visible
      and activity.status = 'completed'

    union all

    select
      request.title,
      request.id::text,
      jsonb_build_object(
        'id', request.id,
        'source', 'request',
        'title', request.title,
        'description', request.description,
        'category', request.kind,
        'requestId', request.id
      )
    from public.wm_requests as request
    join public.wm_release_requests as link
      on link.request_id = request.id
    join public.wm_releases as release
      on release.id = link.release_id
    where request.website_id = p_website_id
      and request.deleted_at is null
      and request.status = 'live'
      and release.status = 'published'
      and release.client_visible
      and release.published_on >= p_month
      and release.published_on < next_month
      and not exists (
        select 1
        from public.wm_activities as activity
        where activity.request_id = request.id
          and activity.report_month = p_month
          and activity.client_visible
      )
  ) as completed;

  select coalesce(
    jsonb_agg(item order by title, item_id),
    '[]'::jsonb
  )
  into open_snapshot
  from (
    select
      activity.title,
      activity.id::text as item_id,
      jsonb_build_object(
        'id', activity.id,
        'source', activity.source,
        'title', activity.title,
        'description', activity.description,
        'category', activity.category,
        'dueOn', activity.due_on,
        'requestId', activity.request_id
      ) as item
    from public.wm_activities as activity
    where activity.website_id = p_website_id
      and activity.report_month <= p_month
      and activity.created_at < month_end_instant
      and activity.client_visible
      and activity.status = 'open'

    union all

    select
      request.title,
      request.id::text,
      jsonb_build_object(
        'id', request.id,
        'source', 'request',
        'title', request.title,
        'description', request.description,
        'category', request.kind,
        'status', request.status,
        'requestId', request.id
      )
    from public.wm_requests as request
    where request.website_id = p_website_id
      and request.created_at < month_end_instant
      and request.deleted_at is null
      and request.status <> 'live'
      and not exists (
        select 1
        from public.wm_activities as activity
        where activity.request_id = request.id
          and activity.report_month <= p_month
          and activity.client_visible
      )
  ) as outstanding;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', release.id,
        'title', release.title,
        'summary', release.summary,
        'publishedOn', release.published_on,
        'liveUrl', release.live_url,
        'hasScreenshot', release.screenshot_path is not null
      )
      order by release.published_on desc, release.id
    ),
    '[]'::jsonb
  )
  into release_snapshot
  from public.wm_releases as release
  where release.website_id = p_website_id
    and release.status = 'published'
    and release.client_visible
    and release.published_on >= p_month
    and release.published_on < next_month;

  insert into public.wm_monthly_recaps (
    website_id,
    report_month,
    completed_items,
    open_items,
    release_items
  )
  values (
    p_website_id,
    p_month,
    completed_snapshot,
    open_snapshot,
    release_snapshot
  )
  on conflict (website_id, report_month) do nothing;

  get diagnostics inserted_count = row_count;
  return inserted_count;
end;
$$;

revoke all
  on function website_manager_private.create_monthly_recap(uuid, date)
  from public, anon, authenticated, service_role;

create function public.wm_generate_monthly_recaps()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  website_record record;
  previous_month date;
  generated_count integer := 0;
begin
  for website_record in
    select
      website.id,
      coalesce(
        organization.timezone,
        'America/New_York'
      ) as timezone
    from public.wm_websites as website
    join public.organizations as organization
      on organization.id = website.organization_id
  loop
    previous_month := (
      date_trunc(
        'month',
        now() at time zone website_record.timezone
      ) - interval '1 month'
    )::date;

    generated_count := generated_count +
      website_manager_private.create_monthly_recap(
        website_record.id,
        previous_month
      );
  end loop;

  return generated_count;
end;
$$;

revoke all
  on function public.wm_generate_monthly_recaps()
  from public, anon, authenticated;

grant execute
  on function public.wm_generate_monthly_recaps()
  to service_role;

create function public.wm_prepare_monthly_recap(
  p_website_id uuid,
  p_month date
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  recap_id uuid;
begin
  if auth.uid() is null
     or not website_manager_private.can_manage_website(
       p_website_id
     ) then
    raise exception 'You cannot manage this website.'
      using errcode = '42501';
  end if;

  perform website_manager_private.create_monthly_recap(
    p_website_id,
    p_month
  );

  select id
  into recap_id
  from public.wm_monthly_recaps
  where website_id = p_website_id
    and report_month = p_month;

  return recap_id;
end;
$$;

revoke all
  on function public.wm_prepare_monthly_recap(uuid, date)
  from public, anon;

grant execute
  on function public.wm_prepare_monthly_recap(uuid, date)
  to authenticated;

commit;