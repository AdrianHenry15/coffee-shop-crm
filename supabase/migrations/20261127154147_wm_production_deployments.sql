begin;

create table public.wm_production_deployments (
  id uuid primary key default gen_random_uuid(),

  website_id uuid not null
    references public.wm_websites(id)
    on delete cascade,

  vercel_project_id text not null
    check (vercel_project_id like 'prj_%'),

  vercel_deployment_id text not null
    check (vercel_deployment_id like 'dpl_%'),

  production_hostname text not null
    check (
      char_length(production_hostname) between 3 and 253
      and production_hostname = lower(production_hostname)
      and production_hostname ~ '^[a-z0-9.-]+$'
    ),

  -- Observation time, not an invented deployment/promotion timestamp.
  first_observed_at timestamptz not null default now(),

  unique (
    website_id,
    production_hostname,
    vercel_deployment_id
  )
);

create index wm_production_deployments_history_idx
  on public.wm_production_deployments (
    website_id,
    first_observed_at desc
  );

alter table public.wm_production_deployments
  enable row level security;

create policy "Read deployments for accessible websites"
on public.wm_production_deployments
for select
to authenticated
using (
  exists (
    select 1
    from public.wm_websites as website
    where website.id = wm_production_deployments.website_id
  )
);

revoke all
  on public.wm_production_deployments
  from anon, authenticated;

grant select
  on public.wm_production_deployments
  to authenticated;

grant all
  on public.wm_production_deployments
  to service_role;

commit;