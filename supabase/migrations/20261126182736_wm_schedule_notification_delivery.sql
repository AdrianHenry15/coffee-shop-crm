begin;

create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;

create function website_manager_private.dispatch_notification_worker()
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  worker_origin text;
  worker_secret text;
  request_id bigint;
begin
  -- Avoid HTTP requests when there is no due work.
  if not exists (
    select 1
    from public.wm_notification_outbox
    where (
      status = 'pending'
      and available_at <= now()
    )
    or (
      status = 'processing'
      and locked_until < now()
    )
  ) then
    return null;
  end if;

  select decrypted_secret
  into worker_origin
  from vault.decrypted_secrets
  where name = 'wm_notification_worker_origin';

  select decrypted_secret
  into worker_secret
  from vault.decrypted_secrets
  where name = 'wm_notification_worker_cron_secret';

  if worker_origin is null
     or worker_secret is null
     or char_length(worker_secret) < 32 then
    raise exception 'Notification worker secrets are not configured.';
  end if;

  if worker_origin !~ '^https://[^/[:space:]]+$'
     and worker_origin !~ '^http://host\.docker\.internal:[0-9]+$' then
    raise exception 'Notification worker origin is invalid.';
  end if;

  select net.http_get(
    url := worker_origin || '/api/cron/notifications',
    headers := jsonb_build_object(
      'Authorization', 'Bearer ' || worker_secret
    ),
    timeout_milliseconds := 55000
  )
  into request_id;

  return request_id;
end;
$$;

revoke all
  on function website_manager_private.dispatch_notification_worker()
  from public, anon, authenticated, service_role;

select cron.schedule(
  'wm-notification-delivery',
  '*/5 * * * *',
  'select website_manager_private.dispatch_notification_worker();'
);

-- Each environment is configured and enabled separately.
select cron.alter_job(
  job_id := (
    select jobid
    from cron.job
    where jobname = 'wm-notification-delivery'
  ),
  active := false
);

commit;