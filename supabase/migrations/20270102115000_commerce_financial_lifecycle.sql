BEGIN;

CREATE OR REPLACE FUNCTION public.financial_report(p_slug text,p_start date,p_end date) RETURNS jsonb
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
        (p.created_at AT TIME ZONE 'UTC')::date
      FROM private.verified_commerce_orders o
      JOIN public.commerce_payments p ON p.order_id=o.id AND p.organization_id=o.organization_id
        AND p.status='succeeded'
      WHERE o.organization_id=merchant
      UNION ALL
      SELECT 'Commerce refund '||r.refund_ref,'refund','Stripe refund','test',r.cents,
        (r.occurred_at AT TIME ZONE 'UTC')::date
      FROM private.commerce_refunds r WHERE r.organization_id=merchant
      UNION ALL
      SELECT 'Commerce fee '||f.transaction_ref,'fee','Stripe processing fee','test',f.cents,
        (f.occurred_at AT TIME ZONE 'UTC')::date
      FROM private.commerce_processor_fees f WHERE f.organization_id=merchant AND f.cents>0
      UNION ALL
      SELECT 'Commerce supplier '||s.order_ref,'supplier','Printify verified cost','test',s.cents,
        (s.verified_at AT TIME ZONE 'UTC')::date
      FROM private.commerce_printify_settlements s WHERE s.organization_id=merchant
    ), filtered AS (
      SELECT * FROM entries WHERE day BETWEEN p_start AND p_end
    ), summaries AS (
      SELECT to_char(day,'YYYY-MM') AS month,
        coalesce(sum(cents) FILTER(WHERE state='actual' AND kind IN ('income','commerce')),0) AS revenue,
        coalesce(sum(cents) FILTER(WHERE state='pending' AND kind IN ('income','commerce')),0) AS pending,
        coalesce(sum(cents) FILTER(WHERE state='projected' AND kind IN ('income','commerce')),0) AS projected,
        coalesce(sum(cents) FILTER(WHERE state='projected' AND kind IN ('expense','supplier','fee')),0) AS projected_costs,
        coalesce(sum(cents) FILTER(WHERE state='actual' AND kind='refund'),0) AS refunds,
        coalesce(sum(cents) FILTER(WHERE state='actual' AND kind='supplier'),0) AS suppliers,
        coalesce(sum(cents) FILTER(WHERE state='actual' AND kind='fee'),0) AS fees,
        coalesce(sum(cents) FILTER(WHERE state='actual' AND kind='expense'),0) AS expenses
      FROM filtered GROUP BY 1
    )
    SELECT jsonb_build_object(
      'rows',(SELECT coalesce(jsonb_agg(to_jsonb(f)||jsonb_build_object('cents',cents::text) ORDER BY day DESC,reference),'[]') FROM filtered f),
      'months',(SELECT coalesce(jsonb_agg(jsonb_build_object('month',month,'revenue',revenue::text,
        'pending',pending::text,'projected',projected::text,'projected_costs',projected_costs::text,'refunds',refunds::text,
        'suppliers',suppliers::text,'fees',fees::text,'expenses',expenses::text,
        'gross',(revenue-refunds-suppliers)::text,'net',(revenue-refunds-suppliers-fees-expenses)::text)
        ORDER BY month DESC),'[]') FROM summaries)
    )
  );
END;
$$;

COMMIT;
