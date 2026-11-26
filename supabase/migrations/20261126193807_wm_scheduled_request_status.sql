begin;

alter table public.wm_requests
  drop constraint wm_requests_status_check;

alter table public.wm_requests
  add constraint wm_requests_status_check check (
    status in (
      'received',
      'in_progress',
      'waiting_on_client',
      'ready_for_review',
      'scheduled',
      'live'
    )
  );

commit;