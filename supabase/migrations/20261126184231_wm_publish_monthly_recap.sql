begin;

create function public.wm_publish_monthly_recap(
  p_recap_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  recap_record public.wm_monthly_recaps%rowtype;
begin
  select *
  into recap_record
  from public.wm_monthly_recaps
  where id = p_recap_id
  for update;

  if not found then
    raise exception 'Recap unavailable.'
      using errcode = '42501';
  end if;

  if auth.uid() is null
     or not website_manager_private.can_manage_website(
       recap_record.website_id
     ) then
    raise exception 'You cannot publish this recap.'
      using errcode = '42501';
  end if;

  -- Repeated calls preserve the original publication timestamp.
  if recap_record.status = 'published' then
    return recap_record.id;
  end if;

  update public.wm_monthly_recaps
  set
    status = 'published',
    published_at = now()
  where id = recap_record.id;

  return recap_record.id;
end;
$$;

revoke all
  on function public.wm_publish_monthly_recap(uuid)
  from public, anon;

grant execute
  on function public.wm_publish_monthly_recap(uuid)
  to authenticated;

commit;