begin;

-- Templates belong to individual websites.
-- Pausing a template stops future generation without removing history.
create table public.wm_maintenance_templates (
  id uuid primary key default gen_random_uuid(),
  website_id uuid not null references public.wm_websites(id),
  title text not null
    check (length(btrim(title)) between 1 and 160),
  description text not null default ''
    check (length(description) <= 5000),
  category text not null default 'general'
    check (
      category in (
        'general',
        'email_forms',
        'database',
        'ai_agents',
        'dependencies',
        'security',
        'content'
      )
    ),
  client_visible boolean not null default false,
  paused boolean not null default false,

  -- Always the first day of the first applicable month.
  starts_month date not null
    check (extract(day from starts_month) = 1),

  created_by uuid default auth.uid()
    references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  unique (id, website_id)
);

-- Supports a composite foreign key that prevents an activity
-- from being attached to another website's request.
alter table public.wm_requests
  add constraint wm_requests_id_website_unique
  unique (id, website_id);

create table public.wm_activities (
  id uuid primary key default gen_random_uuid(),
  website_id uuid not null references public.wm_websites(id),

  source text not null
    check (source in ('recurring', 'one_off', 'request')),

  template_id uuid,
  request_id uuid,

  -- The reporting month, always stored as its first day.
  report_month date not null
    check (extract(day from report_month) = 1),

  title text not null
    check (length(btrim(title)) between 1 and 160),
  description text not null default ''
    check (length(description) <= 5000),

  category text not null default 'general'
    check (
      category in (
        'general',
        'email_forms',
        'database',
        'ai_agents',
        'dependencies',
        'security',
        'content'
      )
    ),

  status text not null default 'open'
    check (status in ('open', 'completed')),

  client_visible boolean not null default false,
  due_on date,
  completed_at timestamptz,

  created_by uuid default auth.uid()
    references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint wm_activity_template_website_fk
    foreign key (template_id, website_id)
    references public.wm_maintenance_templates(id, website_id),

  constraint wm_activity_request_website_fk
    foreign key (request_id, website_id)
    references public.wm_requests(id, website_id),

  constraint wm_activity_source_check check (
    (
      source = 'recurring'
      and template_id is not null
      and request_id is null
    )
    or (
      source = 'one_off'
      and template_id is null
      and request_id is null
    )
    or (
      source = 'request'
      and template_id is null
      and request_id is not null
    )
  ),

  constraint wm_activity_completion_check check (
    (status = 'open' and completed_at is null)
    or
    (status = 'completed' and completed_at is not null)
  ),

  -- Concurrent jobs and repeated runs cannot duplicate monthly tasks.
  constraint wm_activity_template_month_unique
    unique (template_id, report_month),

  -- One activity per linked request.
  constraint wm_activity_request_unique
    unique (request_id)
);

create index wm_templates_website_idx
  on public.wm_maintenance_templates (website_id);

create index wm_activities_website_month_idx
  on public.wm_activities (website_id, report_month desc);

create index wm_activities_open_due_idx
  on public.wm_activities (website_id, due_on)
  where status = 'open';

-- Keep timestamps consistent for UI changes and server jobs.
create function website_manager_private.touch_maintenance_record()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

revoke all on function
  website_manager_private.touch_maintenance_record()
from public, anon, authenticated;

create trigger wm_templates_touch_updated_at
before update on public.wm_maintenance_templates
for each row execute function
  website_manager_private.touch_maintenance_record();

-- Completing an item fills completed_at automatically.
-- Reopening it clears completed_at.
create function website_manager_private.prepare_activity()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'open' then
    new.completed_at := null;
  elsif tg_op = 'INSERT' then
    new.completed_at := coalesce(new.completed_at, now());
  elsif old.status is distinct from new.status then
    new.completed_at := now();
  else
    new.completed_at := coalesce(new.completed_at, now());
  end if;

  new.updated_at := now();
  return new;
end;
$$;

revoke all on function
  website_manager_private.prepare_activity()
from public, anon, authenticated;

create trigger wm_activities_prepare
before insert or update on public.wm_activities
for each row execute function
  website_manager_private.prepare_activity();

alter table public.wm_maintenance_templates
  enable row level security;

alter table public.wm_activities
  enable row level security;

revoke all on
  public.wm_maintenance_templates,
  public.wm_activities
from public, anon, authenticated;

-- Managers can create and edit templates.
-- Use pause instead of deleting templates with generated history.
grant select, insert, update
on public.wm_maintenance_templates
to authenticated;

grant select, insert, update
on public.wm_activities
to authenticated;

grant all on
  public.wm_maintenance_templates,
  public.wm_activities
to service_role;

create policy "Managers read maintenance templates"
on public.wm_maintenance_templates
for select to authenticated
using (
  website_manager_private.can_manage_website(website_id)
);

create policy "Managers create maintenance templates"
on public.wm_maintenance_templates
for insert to authenticated
with check (
  website_manager_private.can_manage_website(website_id)
);

create policy "Managers edit maintenance templates"
on public.wm_maintenance_templates
for update to authenticated
using (
  website_manager_private.can_manage_website(website_id)
)
with check (
  website_manager_private.can_manage_website(website_id)
);

-- Clients can only read client-facing activity for websites
-- they can access under the existing website RLS policies.
create policy "Read accessible maintenance activity"
on public.wm_activities
for select to authenticated
using (
  website_manager_private.can_manage_website(website_id)
  or (
    client_visible
    and exists (
      select 1
      from public.wm_websites as website
      where website.id = wm_activities.website_id
    )
  )
);

create policy "Managers create maintenance activity"
on public.wm_activities
for insert to authenticated
with check (
  website_manager_private.can_manage_website(website_id)
);

create policy "Managers edit maintenance activity"
on public.wm_activities
for update to authenticated
using (
  website_manager_private.can_manage_website(website_id)
)
with check (
  website_manager_private.can_manage_website(website_id)
);

-- The scheduled server job calls this function.
-- With no month supplied, each website uses its organization's timezone.
-- An explicit month supports controlled seed/testing and catch-up runs.
create function public.wm_generate_maintenance_month(
  p_month date default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  inserted_count integer;
begin
  if p_month is not null and extract(day from p_month) <> 1 then
    raise exception 'Supply the first day of the reporting month.'
      using errcode = '22023';
  end if;

  with applicable as (
    select
      template.id,
      template.website_id,
      template.title,
      template.description,
      template.category,
      template.client_visible,
      template.starts_month,
      coalesce(
        p_month,
        date_trunc(
          'month',
          now() at time zone organization.timezone
        )::date
      ) as target_month
    from public.wm_maintenance_templates as template
    join public.wm_websites as website
      on website.id = template.website_id
    join public.organizations as organization
      on organization.id = website.organization_id
    where not template.paused
  )
  insert into public.wm_activities (
    website_id,
    source,
    template_id,
    report_month,
    title,
    description,
    category,
    client_visible,
    due_on,
    created_by
  )
  select
    website_id,
    'recurring',
    id,
    target_month,
    title,
    description,
    category,
    client_visible,
    (
      target_month + interval '1 month' - interval '1 day'
    )::date,
    null
  from applicable
  where starts_month <= target_month
  on conflict (template_id, report_month) do nothing;

  get diagnostics inserted_count = row_count;
  return inserted_count;
end;
$$;

revoke all on function public.wm_generate_maintenance_month(date)
from public, anon, authenticated;

grant execute on function public.wm_generate_maintenance_month(date)
to service_role;

commit;