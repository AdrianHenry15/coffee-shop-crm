-- Synthetic fixtures for local development.
begin;

insert into public.organizations (id, name, slug)
values (
  '6ab08c9a-b8d4-4b2b-82c7-0187765707ff',
  'Demo Workshop',
  'local-demo-workshop'
)
on conflict (id) do nothing;

insert into public.customers (id, organization_id, name, email)
values (
  '1afd0b22-d606-402a-b4a7-527b74ccd128',
  '6ab08c9a-b8d4-4b2b-82c7-0187765707ff',
  'Demo Customer',
  'customer@example.invalid'
)
on conflict (id) do nothing;

commit;
