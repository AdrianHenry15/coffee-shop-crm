BEGIN;
CREATE TABLE private.financial_entries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org uuid NOT NULL REFERENCES public.organizations(id),
  author uuid NOT NULL REFERENCES auth.users(id),
  entry_date date NOT NULL,
  category text NOT NULL CHECK(length(category) BETWEEN 1 AND 100),
  kind text NOT NULL CHECK(kind IN ('income','expense','supplier','fee','refund','transfer','commerce')),
  state text NOT NULL CHECK(state IN ('actual','pending','projected')),
  cents bigint NOT NULL CHECK(cents BETWEEN 1 AND 9999999999),
  reference text NOT NULL CHECK(length(reference) BETWEEN 1 AND 160),
  monthly_until date CHECK(monthly_until IS NULL OR (monthly_until BETWEEN entry_date AND entry_date+interval '5 years'
    AND kind='income' AND state='projected')),
  UNIQUE(org,reference)
);
ALTER TABLE private.financial_entries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.financial_entries FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.financial_report(p_slug text,p_start date,p_end date) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE merchant uuid := private.commercial_org(p_slug);
BEGIN
  IF p_start IS NULL OR p_end IS NULL OR p_end<p_start OR p_end-p_start>366 THEN
    RAISE EXCEPTION 'Invalid date range';
  END IF;
  RETURN (
    WITH entries AS (
      SELECT e.reference, e.kind,e.category,e.state,e.cents,
        (e.entry_date+make_interval(months=>n))::date AS day
      FROM private.financial_entries e
      CROSS JOIN LATERAL generate_series(0,CASE WHEN e.monthly_until IS NULL THEN 0 ELSE 60 END) n
      WHERE e.org=merchant AND e.entry_date<=p_end
        AND (e.entry_date+make_interval(months=>n))::date<=coalesce(e.monthly_until,e.entry_date)
      UNION ALL
      SELECT 'Stripe '||i.stripe_invoice_id,'income','Website subscription',
        CASE WHEN NOT i.stripe_livemode THEN 'test' WHEN i.status='paid' THEN 'actual' ELSE 'pending' END,
        CASE WHEN i.status='paid' THEN i.amount_paid_cents ELSE i.amount_remaining_cents END,
        (coalesce(i.paid_at,i.service_period_start) AT TIME ZONE 'UTC')::date
      FROM public.wm_stripe_invoices i JOIN public.wm_websites w ON w.id=i.website_id
      WHERE w.organization_id=merchant AND i.status IN ('paid','open')
      UNION ALL
      SELECT 'Commerce '||o.id,'commerce','Checkout','test',o.total_cents,
        (o.created_at AT TIME ZONE 'UTC')::date
      FROM public.commerce_orders o WHERE o.organization_id=merchant AND o.status='confirmed'
    ), filtered AS (
      SELECT * FROM entries WHERE day BETWEEN p_start AND p_end
    ), summaries AS (
      SELECT to_char(day,'YYYY-MM') AS month,
        coalesce(sum(cents) FILTER(WHERE state='actual' AND kind IN ('income','commerce')),0) AS revenue,
        coalesce(sum(cents) FILTER(WHERE state='pending' AND kind IN ('income','commerce')),0) AS pending,
        coalesce(sum(cents) FILTER(WHERE state='projected' AND kind IN ('income','commerce')),0) AS projected,
        coalesce(sum(cents) FILTER(WHERE state='actual' AND kind='refund'),0) AS refunds,
        coalesce(sum(cents) FILTER(WHERE state='actual' AND kind='supplier'),0) AS suppliers,
        coalesce(sum(cents) FILTER(WHERE state='actual' AND kind='fee'),0) AS fees,
        coalesce(sum(cents) FILTER(WHERE state='actual' AND kind='expense'),0) AS expenses
      FROM filtered GROUP BY 1
    )
    SELECT jsonb_build_object(
      'rows',(SELECT coalesce(jsonb_agg(to_jsonb(f)||jsonb_build_object('cents',cents::text) ORDER BY day DESC,reference),'[]') FROM filtered f),
      'months',(SELECT coalesce(jsonb_agg(jsonb_build_object('month',month,'revenue',revenue::text,
        'pending',pending::text,'projected',projected::text,'refunds',refunds::text,
        'suppliers',suppliers::text,'fees',fees::text,'expenses',expenses::text,
        'gross',(revenue-refunds-suppliers)::text,'net',(revenue-refunds-suppliers-fees-expenses)::text)
        ORDER BY month DESC),'[]') FROM summaries)
    )
  );
END;
$$;

CREATE FUNCTION public.financial_record(p_slug text,p_data jsonb) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE merchant uuid := private.commercial_org(p_slug);
  ref text := btrim(p_data->>'reference');
BEGIN
  IF ref ~* '^(stripe|commerce) ' THEN RAISE EXCEPTION 'Reserved reference'; END IF;
  IF p_data->>'state'='actual' AND (p_data->>'date')::date>current_date THEN
    RAISE EXCEPTION 'Future transaction';
  END IF;
  INSERT INTO private.financial_entries(org,author,entry_date,category,kind,state,cents,reference,monthly_until)
  VALUES(merchant,auth.uid(),(p_data->>'date')::date,btrim(p_data->>'category'),p_data->>'kind',
    p_data->>'state',(p_data->>'cents')::bigint,ref,nullif(p_data->>'until','')::date);
END;
$$;
REVOKE ALL ON FUNCTION public.financial_record(text,jsonb),public.financial_report(text,date,date) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.financial_record(text,jsonb),public.financial_report(text,date,date) TO authenticated;
COMMIT;
