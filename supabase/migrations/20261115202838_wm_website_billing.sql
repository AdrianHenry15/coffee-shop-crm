create table public.wm_website_billing (
  website_id uuid primary key
    references public.wm_websites(id) on delete cascade,
  stripe_subscription_id text not null unique,
  linked_at timestamptz not null default now()
);

alter table public.wm_website_billing enable row level security;

revoke all on public.wm_website_billing
  from public, anon, authenticated, service_role;

grant select on public.wm_website_billing to service_role;