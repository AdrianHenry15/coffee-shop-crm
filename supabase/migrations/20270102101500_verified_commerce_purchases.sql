BEGIN;

CREATE VIEW private.verified_commerce_orders WITH (security_invoker=true) AS
SELECT o.*
FROM public.commerce_orders o
JOIN public.commerce_payments p ON p.order_id=o.id AND p.organization_id=o.organization_id
  AND p.provider='stripe' AND p.status='succeeded' AND p.amount_cents=o.total_cents AND p.currency=o.currency
JOIN public.commerce_checkout_reservations r ON r.order_id=o.id AND r.organization_id=o.organization_id
  AND r.storefront_id=o.storefront_id AND r.provider_account_ref=p.provider_account_ref
  AND r.environment='test' AND r.status='session_created'
WHERE o.status='confirmed';

REVOKE ALL ON private.verified_commerce_orders FROM PUBLIC,anon,authenticated,service_role;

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
        AND id=(p_data->>'id')::uuid AND status='confirmed' AND lower(customer_email)=verified_email;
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
             WHERE organization_id=merchant AND status='confirmed' AND lower(customer_email)=verified_email))
           OR private.reward_balance(merchant,person)<perk.cost THEN RAISE EXCEPTION 'Ineligible'; END IF;
        INSERT INTO private.reward_ledger(org,member,event_key,points,offer)
        VALUES(merchant,person,'offer:'||perk.id||':'||person,-perk.cost,perk.id) RETURNING id INTO debit_id;
        remaining := perk.cost;
        FOR credit IN SELECT l.id,l.points-coalesce((SELECT sum(a.amount) FROM private.reward_allocations a
          WHERE a.credit=l.id),0) AS available FROM private.reward_ledger l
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
      'orders',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'date',created_at,'total',total_cents,'status',status,
        'claimed',EXISTS(SELECT 1 FROM private.reward_ledger WHERE org=m.org AND event_key='order:'||orders.id)) ORDER BY created_at DESC,id),'[]')
        FROM (
          SELECT v.id,v.created_at,v.total_cents,v.status FROM private.verified_commerce_orders v
          WHERE v.organization_id=m.org AND lower(v.customer_email)=verified_email
          UNION ALL
          SELECT o.id,o.created_at,o.total_cents,o.status FROM public.commerce_orders o
          JOIN private.commerce_checkout_expirations x ON x.order_id=o.id AND x.organization_id=o.organization_id
          WHERE o.organization_id=m.org AND o.status='cancelled' AND lower(o.customer_email)=verified_email
        ) orders),
      'offers',(SELECT coalesce(jsonb_agg(to_jsonb(a)),'[]') FROM private.reward_offers a WHERE org=m.org
        AND current_date BETWEEN starts AND ends AND NOT EXISTS(SELECT 1 FROM private.reward_ledger WHERE offer=a.id AND member=person)
        AND (SELECT count(*) FROM private.reward_ledger WHERE offer=a.id)<a.capacity),
      'history',(SELECT coalesce(jsonb_agg(jsonb_build_object('points',l.points,'date',l.created_at,'expires',l.expires,
        'title',coalesce(a.title,split_part(l.event_key,':',1))) ORDER BY l.created_at DESC),'[]')
        FROM private.reward_ledger l LEFT JOIN private.reward_offers a ON a.id=l.offer WHERE l.org=m.org AND l.member=person)
      )),'[]') FROM private.reward_members m JOIN public.organizations o ON o.id=m.org WHERE m.member=person AND m.active));
END;
$$;
COMMIT;
