begin;

alter table public.wm_releases
  add column screenshot_path text;

alter table public.wm_releases
  add constraint wm_release_screenshot_path_check check (
    screenshot_path is null
    or (
      split_part(screenshot_path, '/', 1) = id::text
      and screenshot_path ~
        '^[0-9a-f-]{36}/[0-9a-f-]{36}\.(png|jpg|webp)$'
    )
  );

insert into storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
values (
  'wm-release-screenshots',
  'wm-release-screenshots',
  false,
  10485760,
  array['image/png', 'image/jpeg', 'image/webp']
);

create policy "Managers can upload release screenshots"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'wm-release-screenshots'
  and exists (
    select 1
    from public.wm_releases as release
    where release.id::text = split_part(name, '/', 1)
      and release.source = 'manual'
      and website_manager_private.can_manage_website(
        release.website_id
      )
  )
);

create policy "Read accessible release screenshots"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'wm-release-screenshots'
  and exists (
    select 1
    from public.wm_releases as release
    where release.id::text = split_part(name, '/', 1)
      and (
        website_manager_private.can_manage_website(
          release.website_id
        )
        or release.screenshot_path = name
      )
  )
);

create policy "Managers can remove release screenshots"
on storage.objects
for delete
to authenticated
using (
  bucket_id = 'wm-release-screenshots'
  and exists (
    select 1
    from public.wm_releases as release
    where release.id::text = split_part(name, '/', 1)
      and release.source = 'manual'
      and website_manager_private.can_manage_website(
        release.website_id
      )
  )
);

commit;