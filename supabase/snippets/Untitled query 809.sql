select policyname, qual
from pg_policies
where schemaname = 'public'
  and tablename = 'wm_stripe_invoices';