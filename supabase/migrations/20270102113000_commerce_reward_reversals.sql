BEGIN;

-- Keep original credits and allocations immutable. Refund reference uniqueness makes
-- each credit's effective value independent of event delivery order or retries.
CREATE VIEW private.reward_credit_values WITH (security_invoker=true) AS
SELECT l.*,
  coalesce(floor(l.points::numeric*refund.cents/nullif(o.total_cents,0)),0)::bigint AS reversed,
  refund.occurred_at AS reversed_at,
  coalesce((SELECT sum(a.amount)::bigint FROM private.reward_allocations a WHERE a.credit=l.id),0) AS spent
FROM private.reward_ledger l
LEFT JOIN LATERAL (
  SELECT CASE WHEN l.event_key LIKE 'order:%' THEN l.event_key ELSE (
    SELECT origin.event_key FROM private.reward_ledger origin
    WHERE l.event_key LIKE 'referral:%' AND origin.org=l.org
      AND origin.member::text=split_part(l.event_key,':',2) AND origin.event_key LIKE 'order:%'
    ORDER BY origin.created_at,origin.id LIMIT 1
  ) END AS order_key
) source ON true
LEFT JOIN public.commerce_orders o ON o.organization_id=l.org
  AND o.id=CASE WHEN source.order_key ~ '^order:[0-9a-f-]{36}$' THEN split_part(source.order_key,':',2)::uuid END
LEFT JOIN LATERAL (
  SELECT sum(r.cents)::bigint AS cents,max(r.occurred_at) AS occurred_at
  FROM public.commerce_payments p JOIN private.commerce_refunds r ON r.payment_id=p.id AND r.organization_id=p.organization_id
  WHERE p.order_id=o.id AND p.organization_id=o.organization_id
) refund ON true
WHERE l.points>0;
REVOKE ALL ON private.reward_credit_values FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION private.reward_balance(merchant uuid,person uuid) RETURNS bigint
LANGUAGE sql STABLE SET search_path='' AS $$
  SELECT greatest(coalesce(sum(
    CASE WHEN v.expires IS NULL OR v.expires>now() THEN greatest(v.points-v.reversed-v.spent,0)
      ELSE 0 END - greatest(v.spent-(v.points-v.reversed),0)
  ),0),0)::bigint
  FROM private.reward_credit_values v WHERE v.org=merchant AND v.member=person;
$$;

CREATE OR REPLACE FUNCTION public.consumer_portal(p_action text,p_data jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE person uuid := auth.uid();
  merchant uuid;
  program private.reward_programs;
  membership private.reward_members;
  perk private.reward_offers;
  purchase public.commerce_orders;
  points bigint;
  bonus integer;
  expires_at timestamptz;
  verified_email text;
  debit_id uuid;
  credit record;
  remaining bigint;
BEGIN
  IF person IS NULL THEN RAISE EXCEPTION 'Sign in required'; END IF;
  SELECT lower(email) INTO verified_email FROM auth.users WHERE id=person AND email_confirmed_at IS NOT NULL;
  IF p_action='profile' THEN
    INSERT INTO private.consumer_profiles VALUES(person,btrim(p_data->>'name'))
    ON CONFLICT(member) DO UPDATE SET name=excluded.name;
  ELSIF p_action IN ('receipt','correct') THEN
    IF (p_data->>'date')::date>current_date THEN RAISE EXCEPTION 'Invalid date'; END IF;
    IF p_action='receipt' THEN
      IF NOT EXISTS(SELECT 1 FROM storage.objects WHERE bucket_id='consumer-receipts'
        AND name=person::text||'/'||(p_data->>'id')) THEN RAISE EXCEPTION 'Receipt image required'; END IF;
      INSERT INTO private.consumer_receipts(id,member,merchant,purchased,cents,digest)
      VALUES((p_data->>'id')::uuid,person,btrim(p_data->>'merchant'),(p_data->>'date')::date,
        (p_data->>'cents')::bigint,p_data->>'digest');
    ELSE
      UPDATE private.consumer_receipts SET merchant=btrim(p_data->>'merchant'),
        purchased=(p_data->>'date')::date,cents=(p_data->>'cents')::bigint
      WHERE member=person AND id=(p_data->>'id')::uuid;
      IF NOT FOUND THEN RAISE EXCEPTION 'Receipt unavailable'; END IF;
    END IF;
  ELSIF p_action IN ('join','leave','redeem','earn') THEN
    SELECT id INTO merchant FROM public.organizations WHERE slug=p_data->>'slug' FOR UPDATE;
    SELECT * INTO program FROM private.reward_programs WHERE org=merchant;
    IF NOT FOUND THEN RAISE EXCEPTION 'Program unavailable'; END IF;
    IF p_action<>'leave' THEN PERFORM private.require_crm_capacity_access(merchant); END IF;
    SELECT * INTO membership FROM private.reward_members WHERE org=merchant AND member=person;
    IF p_action='join' THEN
      IF verified_email IS NULL OR p_data->>'consent' IS DISTINCT FROM 'on' THEN RAISE EXCEPTION 'Consent required'; END IF;
      INSERT INTO private.reward_members(org,member,referrer)
      VALUES(merchant,person,(SELECT member FROM private.reward_members WHERE org=merchant AND active
        AND referral_code=nullif(p_data->>'referral','')::uuid))
      ON CONFLICT(org,member) DO UPDATE SET active=true,consented_at=now() WHERE NOT reward_members.active;
    ELSIF p_action='leave' THEN
      UPDATE private.reward_members SET active=false WHERE org=merchant AND member=person;
    ELSIF membership.active IS DISTINCT FROM true OR verified_email IS NULL THEN
      RAISE EXCEPTION 'Membership required';
    ELSIF p_action='earn' THEN
      SELECT * INTO purchase FROM private.verified_commerce_orders WHERE organization_id=merchant
        AND id=(p_data->>'id')::uuid AND status='confirmed' AND lower(customer_email)=verified_email
        AND coalesce((SELECT t.cents FROM private.commerce_refund_totals t WHERE t.order_id=verified_commerce_orders.id
          AND t.organization_id=merchant),0)<total_cents;
      IF NOT FOUND THEN RAISE EXCEPTION 'Purchase unavailable'; END IF;
      IF NOT EXISTS(SELECT 1 FROM private.reward_ledger WHERE org=merchant AND event_key='order:'||purchase.id) THEN
        points := floor((purchase.subtotal_cents-purchase.discount_cents)::numeric * program.points_per_dollar / 100);
        bonus := CASE WHEN membership.referrer IS NOT NULL AND NOT EXISTS(
          SELECT 1 FROM private.reward_ledger WHERE org=merchant AND member=person AND event_key LIKE 'order:%')
          AND EXISTS(SELECT 1 FROM private.reward_members WHERE org=merchant AND member=membership.referrer AND active)
          THEN program.referral_points ELSE 0 END;
        IF points<=0 OR points+bonus+(SELECT coalesce(sum(l.points),0) FROM private.reward_ledger l
          WHERE l.org=merchant AND l.points>0)>program.budget THEN RAISE EXCEPTION 'Reward unavailable'; END IF;
        expires_at := now()+make_interval(days=>program.expiry_days);
        INSERT INTO private.reward_ledger(org,member,event_key,points,expires)
        VALUES(merchant,person,'order:'||purchase.id,points,expires_at);
        IF bonus>0 THEN
          INSERT INTO private.reward_ledger(org,member,event_key,points,expires)
          VALUES(merchant,membership.referrer,'referral:'||person,bonus,expires_at);
        END IF;
      END IF;
    ELSE
      SELECT * INTO perk FROM private.reward_offers WHERE org=merchant AND id=(p_data->>'id')::uuid
        AND current_date BETWEEN starts AND ends;
      IF NOT FOUND THEN RAISE EXCEPTION 'Offer unavailable'; END IF;
      IF NOT EXISTS(SELECT 1 FROM private.reward_ledger WHERE offer=perk.id AND member=person) THEN
        IF (SELECT count(*) FROM private.reward_ledger WHERE offer=perk.id)>=perk.capacity
           OR (perk.purchase_required AND NOT EXISTS(SELECT 1 FROM private.verified_commerce_orders
             WHERE organization_id=merchant AND status='confirmed' AND lower(customer_email)=verified_email
               AND coalesce((SELECT t.cents FROM private.commerce_refund_totals t
                 WHERE t.order_id=verified_commerce_orders.id AND t.organization_id=merchant),0)<total_cents))
           OR private.reward_balance(merchant,person)<perk.cost THEN RAISE EXCEPTION 'Ineligible'; END IF;
        INSERT INTO private.reward_ledger(org,member,event_key,points,offer)
        VALUES(merchant,person,'offer:'||perk.id||':'||person,-perk.cost,perk.id) RETURNING id INTO debit_id;
        remaining := perk.cost;
        FOR credit IN SELECT l.id,l.points-l.reversed-l.spent AS available FROM private.reward_credit_values l
          WHERE l.org=merchant AND l.member=person AND l.points>0 AND (l.expires IS NULL OR l.expires>now())
          ORDER BY l.expires NULLS LAST,l.created_at,l.id
        LOOP
          EXIT WHEN remaining=0;
          IF credit.available>0 THEN
            INSERT INTO private.reward_allocations VALUES(credit.id,debit_id,least(remaining,credit.available));
            remaining := remaining-credit.available;
          END IF;
        END LOOP;
        IF remaining<>0 THEN RAISE EXCEPTION 'Insufficient points'; END IF;
      END IF;
    END IF;
  ELSIF p_action<>'read' THEN RAISE EXCEPTION 'Invalid operation';
  END IF;
  RETURN jsonb_build_object(
    'name',(SELECT name FROM private.consumer_profiles WHERE member=person),
    'receipts',(SELECT coalesce(jsonb_agg(to_jsonb(r)-'member'-'digest' ORDER BY purchased DESC),'[]') FROM private.consumer_receipts r WHERE member=person),
    'programs',(SELECT coalesce(jsonb_agg(jsonb_build_object('slug',o.slug,'name',o.name,'code',m.referral_code,
      'balance',private.reward_balance(m.org,person),
      'orders',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'date',created_at,'total',total_cents,'status',status,'refunded',refunded,
        'shipping',shipping,'carrier',carrier,'tracking',tracking,
        'claimed',EXISTS(SELECT 1 FROM private.reward_ledger WHERE org=m.org AND event_key='order:'||orders.id)) ORDER BY created_at DESC,id),'[]')
        FROM (
          SELECT v.id,v.created_at,v.total_cents,
            CASE WHEN r.cents=v.total_cents THEN 'refunded' WHEN r.cents>0 THEN 'partially_refunded' ELSE v.status END AS status,
            coalesce(r.cents,0) AS refunded,s.status AS shipping,s.carrier,s.tracking_number AS tracking
          FROM private.verified_commerce_orders v
          LEFT JOIN private.commerce_refund_totals r ON r.order_id=v.id AND r.organization_id=v.organization_id
          LEFT JOIN LATERAL (
            SELECT ship.status,ship.carrier,ship.tracking_number FROM public.commerce_order_items i
            JOIN public.commerce_fulfillments f ON f.order_item_id=i.id AND f.organization_id=i.organization_id
            JOIN public.commerce_shipments ship ON ship.fulfillment_id=f.id AND ship.organization_id=f.organization_id
            WHERE i.order_id=v.id AND i.organization_id=v.organization_id ORDER BY ship.created_at DESC LIMIT 1
          ) s ON true
          WHERE v.organization_id=m.org AND lower(v.customer_email)=verified_email
          UNION ALL
          SELECT o.id,o.created_at,o.total_cents,o.status,0,NULL,NULL,NULL FROM public.commerce_orders o
          JOIN private.commerce_checkout_expirations x ON x.order_id=o.id AND x.organization_id=o.organization_id
          WHERE o.organization_id=m.org AND o.status='cancelled' AND lower(o.customer_email)=verified_email
        ) orders),
      'offers',(SELECT coalesce(jsonb_agg(to_jsonb(a)),'[]') FROM private.reward_offers a WHERE org=m.org
        AND current_date BETWEEN starts AND ends AND NOT EXISTS(SELECT 1 FROM private.reward_ledger WHERE offer=a.id AND member=person)
        AND (SELECT count(*) FROM private.reward_ledger WHERE offer=a.id)<a.capacity),
      'history',(SELECT coalesce(jsonb_agg(to_jsonb(h) ORDER BY h.date DESC),'[]') FROM (
        SELECT l.points,l.created_at AS date,l.expires,coalesce(a.title,split_part(l.event_key,':',1)) AS title,
          CASE WHEN l.offer IS NULL THEN 'credit' ELSE 'redemption' END AS kind
        FROM private.reward_ledger l LEFT JOIN private.reward_offers a ON a.id=l.offer
        WHERE l.org=m.org AND l.member=person
        UNION ALL
        SELECT -v.reversed,v.reversed_at,NULL,'Purchase refund','reversal'
        FROM private.reward_credit_values v WHERE v.org=m.org AND v.member=person AND v.reversed>0
      ) h)
      )),'[]') FROM private.reward_members m JOIN public.organizations o ON o.id=m.org WHERE m.member=person AND m.active));
END;
$$;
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
      FROM (SELECT * FROM (SELECT id, created_at AS date, points, expires,
        CASE WHEN offer IS NOT NULL THEN 'Redemption'
          WHEN event_key LIKE 'referral:%' THEN 'Referral' ELSE 'Purchase' END AS kind
        FROM private.reward_ledger WHERE org=merchant
        UNION ALL
        SELECT id,reversed_at,-reversed,NULL,'Refund reversal' FROM private.reward_credit_values WHERE org=merchant AND reversed>0
      ) history ORDER BY date DESC,id DESC LIMIT 50) a),
    'offers',(SELECT coalesce(jsonb_agg(to_jsonb(o)||jsonb_build_object('used',
      (SELECT count(*) FROM private.reward_ledger WHERE offer=o.id))), '[]') FROM private.reward_offers o WHERE org=merchant));
END;
$$;

COMMIT;
