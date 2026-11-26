begin;

create function public.wm_save_maintenance_template(
  p_id uuid,
  p_website_id uuid,
  p_title text,
  p_description text,
  p_category text,
  p_client_visible boolean,
  p_paused boolean,
  p_include_current_month boolean,
  p_expected_updated_at timestamptz default null
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  saved public.wm_maintenance_templates;
  local_month date;
  organization_timezone text;
begin
  if auth.uid() is null
    or not website_manager_private.can_manage_website(p_website_id)
  then
    raise exception 'You cannot manage maintenance for this website.'
      using errcode = '42501';
  end if;

  select organization.timezone
  into organization_timezone
  from public.wm_websites as website
  join public.organizations as organization
    on organization.id = website.organization_id
  where website.id = p_website_id;

  if organization_timezone is null then
    raise exception 'Could not determine the website timezone.';
  end if;

  local_month := date_trunc(
    'month',
    now() at time zone organization_timezone
  )::date;

  if p_title is null
    or length(btrim(p_title)) not between 1 and 160
    or p_description is null
    or length(p_description) > 5000
    or p_category is null
    or p_client_visible is null
    or p_paused is null
    or p_include_current_month is null
  then
    raise exception 'Check the template fields.'
      using errcode = '22023';
  end if;

  if p_expected_updated_at is null then
    insert into public.wm_maintenance_templates (
      id,
      website_id,
      title,
      description,
      category,
      client_visible,
      paused,
      starts_month,
      created_by
    )
    values (
      p_id,
      p_website_id,
      btrim(p_title),
      btrim(p_description),
      p_category,
      p_client_visible,
      p_paused,
      case
        when p_include_current_month then local_month
        else (local_month + interval '1 month')::date
      end,
      auth.uid()
    )
    on conflict (id) do nothing;

    select *
    into saved
    from public.wm_maintenance_templates
    where id = p_id
    for update;

    -- Retrying the same creation is safe.
    -- Reusing an ID for different content is rejected.
    if saved.id is null
      or saved.website_id is distinct from p_website_id
      or saved.title is distinct from btrim(p_title)
      or saved.description is distinct from btrim(p_description)
      or saved.category is distinct from p_category
      or saved.client_visible is distinct from p_client_visible
      or saved.paused is distinct from p_paused
      or saved.starts_month is distinct from (
        case
          when p_include_current_month then local_month
          else (local_month + interval '1 month')::date
        end
      )
    then
      raise exception 'This template already changed. Refresh before saving.'
        using errcode = '40001';
    end if;
  else
    update public.wm_maintenance_templates
    set
      title = btrim(p_title),
      description = btrim(p_description),
      category = p_category,
      client_visible = p_client_visible,
      paused = p_paused
    where id = p_id
      and website_id = p_website_id
      and updated_at = p_expected_updated_at
    returning * into saved;

    if saved.id is null then
      raise exception 'This template changed. Refresh before saving again.'
        using errcode = '40001';
    end if;
  end if;

  if p_include_current_month
    and not saved.paused
    and saved.starts_month <= local_month
  then
    insert into public.wm_activities (
      website_id,
      source,
      template_id,
      report_month,
      title,
      description,
      category,
      client_visible,
      due_on,
      created_by
    )
    values (
      saved.website_id,
      'recurring',
      saved.id,
      local_month,
      saved.title,
      saved.description,
      saved.category,
      saved.client_visible,
      (
        local_month + interval '1 month' - interval '1 day'
      )::date,
      auth.uid()
    )
    on conflict (template_id, report_month) do nothing;
  end if;

  return to_jsonb(saved);
end;
$$;

revoke all on function public.wm_save_maintenance_template(
  uuid, uuid, text, text, text, boolean, boolean, boolean, timestamptz
) from public, anon, authenticated;

grant execute on function public.wm_save_maintenance_template(
  uuid, uuid, text, text, text, boolean, boolean, boolean, timestamptz
) to authenticated;

commit;