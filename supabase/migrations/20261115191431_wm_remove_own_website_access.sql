create or replace function public.wm_remove_own_website_access()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_id uuid := auth.uid();
  removed_count integer;
begin
  if actor_id is null then
    raise exception 'Sign in before removing website access'
      using errcode = '42501';
  end if;

  if exists (select 1 from public.wm_managed_website_ids()) then
    raise exception 'This account manages websites. Contact TGS to change its access.'
      using errcode = '42501';
  end if;

  delete from public.wm_website_members
  where user_id = actor_id;

  get diagnostics removed_count = row_count;
  return removed_count;
end;
$$;

revoke all on function public.wm_remove_own_website_access()
  from public, anon;

grant execute on function public.wm_remove_own_website_access()
  to authenticated;