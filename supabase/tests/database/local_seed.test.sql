begin;

create extension if not exists pgtap with schema extensions;

select plan(1);

select is(
  (
    select count(*)
    from public.customers as customer
    join public.organizations as organization on organization.id = customer.organization_id
    where organization.slug = 'local-demo-workshop'
      and customer.email = 'customer@example.invalid'
  ),
  1::bigint,
  'Local seed creates one synthetic customer in the demo organization'
);

select * from finish();
rollback;
