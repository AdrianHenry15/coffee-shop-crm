BEGIN;

ALTER TABLE private.reward_programs ADD COLUMN discoverable boolean NOT NULL DEFAULT false;
CREATE OR REPLACE FUNCTION public.reward_admin(p_slug text,p_action text,p_data jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE merchant uuid := private.commercial_org(p_slug);
BEGIN
  PERFORM 1 FROM public.organizations WHERE id=merchant FOR UPDATE;
  IF p_action='program' THEN
    INSERT INTO private.reward_programs(org,points_per_dollar,expiry_days,budget,referral_points) VALUES(merchant,(p_data->>'rate')::int,
      nullif(p_data->>'days','')::int,(p_data->>'budget')::bigint,(p_data->>'referral')::int)
    ON CONFLICT(org) DO UPDATE SET points_per_dollar=excluded.points_per_dollar,
      expiry_days=excluded.expiry_days,budget=excluded.budget,referral_points=excluded.referral_points
    WHERE excluded.budget >= (SELECT coalesce(sum(points),0) FROM private.reward_ledger WHERE org=merchant AND points>0);
    IF NOT FOUND THEN RAISE EXCEPTION 'Budget already committed'; END IF;
  ELSIF p_action='discovery' THEN
    UPDATE private.reward_programs SET discoverable=coalesce(p_data->>'enabled'='on',false)
    WHERE org=merchant;
    IF NOT FOUND THEN RAISE EXCEPTION 'Program unavailable'; END IF;
  ELSIF p_action='offer' THEN
    INSERT INTO private.reward_offers(org,title,cost,starts,ends,capacity,purchase_required)
    VALUES(merchant,btrim(p_data->>'title'),(p_data->>'cost')::int,(p_data->>'starts')::date,
      (p_data->>'ends')::date,(p_data->>'capacity')::int,coalesce(p_data->>'purchase'='on',false));
  ELSIF p_action<>'read' THEN RAISE EXCEPTION 'Invalid operation';
  END IF;
  RETURN jsonb_build_object('program',(SELECT to_jsonb(p) FROM private.reward_programs p WHERE org=merchant),
    'issued',(SELECT coalesce(sum(points),0) FROM private.reward_ledger WHERE org=merchant AND points>0),
    'activity',(SELECT coalesce(jsonb_agg(to_jsonb(a) ORDER BY a.date DESC,a.id DESC),'[]')
      FROM (SELECT id, created_at AS date, points, expires,
        CASE WHEN offer IS NOT NULL THEN 'Redemption'
          WHEN event_key LIKE 'referral:%' THEN 'Referral' ELSE 'Purchase' END AS kind
        FROM private.reward_ledger WHERE org=merchant ORDER BY created_at DESC,id DESC LIMIT 50) a),
    'offers',(SELECT coalesce(jsonb_agg(to_jsonb(o)||jsonb_build_object('used',
      (SELECT count(*) FROM private.reward_ledger WHERE offer=o.id))), '[]') FROM private.reward_offers o WHERE org=merchant));
END;
$$;

CREATE FUNCTION public.consumer_discover_perks(p_after text DEFAULT '')
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT coalesce(jsonb_agg(to_jsonb(results) ORDER BY results.slug), '[]')
  FROM (
    SELECT o.slug, o.name, (
      SELECT coalesce(jsonb_agg(to_jsonb(offers) ORDER BY offers.ends,offers.id), '[]')
      FROM (
        SELECT a.id,a.title,a.cost,a.ends,a.purchase_required
        FROM private.reward_offers a
        WHERE a.org=o.id AND current_date BETWEEN a.starts AND a.ends
          AND (SELECT count(*) FROM private.reward_ledger WHERE offer=a.id)<a.capacity
        ORDER BY a.ends,a.id LIMIT 10
      ) offers
    ) AS offers
    FROM private.reward_programs p
    JOIN public.organizations o ON o.id=p.org
    JOIN public.organization_subscriptions s ON s.organization_id=o.id
    WHERE auth.uid() IS NOT NULL AND p.discoverable AND o.slug>coalesce(p_after,'')
      AND (s.status IN ('active','trialing') OR private.has_crm_partner_access(o.id))
    ORDER BY o.slug LIMIT 21
  ) results;
$$;

REVOKE ALL ON FUNCTION public.consumer_discover_perks(text) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.consumer_discover_perks(text) TO authenticated;

COMMIT;
