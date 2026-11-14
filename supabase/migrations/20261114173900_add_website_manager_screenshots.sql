begin;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'wm-request-screenshots',
  'wm-request-screenshots',
  false,
  5242880,
  array['image/png', 'image/jpeg', 'image/webp']
);

create policy "Read screenshots for accessible website requests"
on storage.objects for select to authenticated
using (
  bucket_id = 'wm-request-screenshots'
  and exists (
    select 1
    from public.wm_requests as request
    where storage.objects.name = request.id::text || '/screenshot'
  )
);

create policy "Attach screenshots to own or managed website requests"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'wm-request-screenshots'
  and exists (
    select 1
    from public.wm_requests as request
    where storage.objects.name = request.id::text || '/screenshot'
      and (
        request.submitted_by = (select auth.uid())
        or website_manager_private.can_manage_website(request.website_id)
      )
  )
);

commit;