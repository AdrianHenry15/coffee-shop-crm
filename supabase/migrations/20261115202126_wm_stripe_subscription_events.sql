create table public.wm_stripe_subscription_events (
  stripe_event_id text primary key,
  stripe_event_type text not null,
  stripe_subscription_id text not null,
  stripe_customer_id text not null,
  subscription_status text not null,
  stripe_created_at timestamptz not null,
  received_at timestamptz not null default now()
);

create index wm_stripe_subscription_events_subscription_idx
  on public.wm_stripe_subscription_events (
    stripe_subscription_id,
    stripe_created_at desc
  );

alter table public.wm_stripe_subscription_events enable row level security;

revoke all on public.wm_stripe_subscription_events
  from public, anon, authenticated, service_role;

grant select, insert on public.wm_stripe_subscription_events
  to service_role;