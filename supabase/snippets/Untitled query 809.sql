select
  to_regclass('public.wm_releases') is not null
    as releases_ready,

  exists (
    select 1
    from pg_class
    where oid = to_regclass('public.wm_releases')
      and relrowsecurity
  ) as release_permissions_enabled;