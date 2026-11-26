create table public.wm_stripe_billing_contacts (
  stripe_customer_id text primary key,
  user_id uuid not null references auth.users(id) on delete cascade
);

create index wm_stripe_billing_contacts_user_idx
  on public.wm_stripe_billing_contacts (user_id);

alter table public.wm_stripe_billing_contacts enable row level security;

revoke all on public.wm_stripe_billing_contacts
  from public, anon, authenticated, service_role;

grant select on public.wm_stripe_billing_contacts to service_role;