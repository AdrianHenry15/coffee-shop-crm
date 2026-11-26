begin;

create function public.wm_auto_publish_monthly_recaps()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  published_count integer;
begin
  with eligible as (
    select
      recap.id,
      date_trunc(
        'month',
        now() at time zone coalesce(
          organization.timezone,
          'America/New_York'
        )
      ) as local_month,
      coalesce(
        organization.timezone,
        'America/New_York'
      ) as organization_timezone
    from public.wm_monthly_recaps as recap
    join public.wm_websites as website
      on website.id = recap.website_id
    join public.organizations as organization
      on organization.id = website.organization_id
    where recap.status = 'draft'
  ),
  published as (
    update public.wm_monthly_recaps as recap
    set
      status = 'published',
      published_at = now()
    from eligible
    where recap.id = eligible.id

      -- Only automatically publish the most recently completed month.
      and recap.report_month = (
        eligible.local_month - interval '1 month'
      )::date

      -- Leave older saved drafts for manual publication.
      and recap.generated_at >= (
        eligible.local_month
        at time zone eligible.organization_timezone
      )
    returning recap.id
  )
  select count(*)::integer
  into published_count
  from published;

  return published_count;
end;
$$;

revoke all
  on function public.wm_auto_publish_monthly_recaps()
  from public, anon, authenticated;

grant execute
  on function public.wm_auto_publish_monthly_recaps()
  to service_role;

commit;