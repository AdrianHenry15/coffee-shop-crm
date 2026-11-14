begin;

create function public.wm_managed_website_ids()
returns table (website_id uuid)
language sql
stable
security invoker
set search_path = ''
as $$
  select website.id
  from public.wm_websites as website
  where website_manager_private.can_manage_website(website.id);
$$;

revoke all on function public.wm_managed_website_ids()
  from public, anon, authenticated;

grant execute on function public.wm_managed_website_ids()
  to authenticated;

commit;