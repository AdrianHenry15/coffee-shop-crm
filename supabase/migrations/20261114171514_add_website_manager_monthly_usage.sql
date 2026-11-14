begin;

create function public.wm_monthly_usage()
returns table (
  website_id uuid,
  website_name text,
  allowance_minutes integer,
  used_minutes bigint
)
language sql
stable
security invoker
set search_path = ''
as $$
  with month_start as (
    select date_trunc(
      'month',
      statement_timestamp() at time zone 'America/New_York'
    )::date as first_day
  ),
  monthly_totals as (
    select request.website_id, sum(entry.minutes) as used_minutes
    from public.wm_time_entries as entry
    join public.wm_requests as request on request.id = entry.request_id
    cross join month_start
    where entry.worked_on >= month_start.first_day
      and entry.worked_on < (month_start.first_day + interval '1 month')::date
    group by request.website_id
  )
  select
    website.id,
    website.name,
    website.monthly_allowance_minutes,
    coalesce(monthly_totals.used_minutes, 0)
  from public.wm_websites as website
  left join monthly_totals on monthly_totals.website_id = website.id
  order by website.name, website.id;
$$;

revoke all on function public.wm_monthly_usage()
  from public, anon, authenticated;

grant execute on function public.wm_monthly_usage()
  to authenticated;

commit;