begin;

select set_config('wm_test.client_email', 'REPLACE_WITH_TEST_CLIENT_EMAIL', true);

do $$
declare
  client_id uuid;
  ticket_id uuid;
begin
  select id into client_id
  from auth.users
  where lower(email) = lower(current_setting('wm_test.client_email'));

  if client_id is null then
    raise exception 'Use the email of an existing local test client';
  end if;

  select r.id into ticket_id
  from public.wm_requests as r
  join public.wm_website_members as m
    on m.website_id = r.website_id and m.user_id = client_id
  join storage.objects as s
    on s.bucket_id = 'wm-request-screenshots'
    and s.name = r.id::text || '/screenshot'
  where r.submitted_by = client_id
    and r.deleted_at is null
  limit 1;

  if ticket_id is null then
    raise exception 'The test client needs an active request with a screenshot';
  end if;

  perform set_config('wm_test.client_id', client_id::text, true);
  perform set_config('wm_test.ticket_id', ticket_id::text, true);
  perform set_config('request.jwt.claim.sub', client_id::text, true);
  perform set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', client_id, 'role', 'authenticated')::text,
    true
  );
end;
$$;

set local role authenticated;

do $$
declare
  ticket_id uuid := current_setting('wm_test.ticket_id')::uuid;
  screenshot_path text := ticket_id::text || '/screenshot';
begin
  if not exists (select 1 from public.wm_requests where id = ticket_id)
     or not exists (
       select 1 from storage.objects
       where bucket_id = 'wm-request-screenshots' and name = screenshot_path
     ) then
    raise exception 'The client must be able to see the test ticket and screenshot before removal';
  end if;

  if public.wm_remove_own_website_access() < 1 then
    raise exception 'Expected at least one assignment to be removed';
  end if;

  if exists (select 1 from public.wm_website_members where user_id = auth.uid())
     or exists (select 1 from public.wm_requests where id = ticket_id)
     or exists (
       select 1 from storage.objects
       where bucket_id = 'wm-request-screenshots' and name = screenshot_path
     ) then
    raise exception 'The client retained access after removal';
  end if;

  if public.wm_remove_own_website_access() <> 0 then
    raise exception 'A second removal should return zero';
  end if;
end;
$$;

reset role;

do $$
declare
  ticket_id uuid := current_setting('wm_test.ticket_id')::uuid;
begin
  if not exists (
    select 1 from auth.users
    where id = current_setting('wm_test.client_id')::uuid
  ) or not exists (
    select 1 from public.wm_requests where id = ticket_id
  ) or not exists (
    select 1 from storage.objects
    where bucket_id = 'wm-request-screenshots'
      and name = ticket_id::text || '/screenshot'
  ) then
    raise exception 'Removal changed the shared login or ticket history';
  end if;
end;
$$;

select 'PASS: client access revoked, retry safe, login and history preserved' as result;

rollback;