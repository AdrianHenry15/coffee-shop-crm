begin;

set local role authenticated;
set local request.jwt.claim.sub = '866d6d9d-d26c-4480-a254-6608fa9bc631';

update public.wm_requests
set status = 'waiting_on_client'
where id = '75822943-0533-4bb4-ac9b-6fb6aec3e35b';

commit;

select title, status
from public.wm_requests
where id = '75822943-0533-4bb4-ac9b-6fb6aec3e35b';