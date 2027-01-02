BEGIN;
CREATE TABLE private.reward_programs (
  org uuid PRIMARY KEY REFERENCES public.organizations(id),
  points_per_dollar integer NOT NULL CHECK(points_per_dollar BETWEEN 1 AND 1000),
  expiry_days integer CHECK(expiry_days BETWEEN 1 AND 3650),
  budget bigint NOT NULL CHECK(budget BETWEEN 0 AND 1000000000),
  referral_points integer NOT NULL CHECK(referral_points BETWEEN 0 AND 100000)
);
CREATE TABLE private.reward_members (
  org uuid REFERENCES private.reward_programs(org),
  member uuid REFERENCES auth.users(id),
  consented_at timestamptz NOT NULL DEFAULT now(),
  active boolean NOT NULL DEFAULT true,
  referral_code uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  referrer uuid,
  PRIMARY KEY(org,member),
  FOREIGN KEY(org,referrer) REFERENCES private.reward_members(org,member),
  CHECK(referrer<>member)
);
CREATE TABLE private.reward_offers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org uuid NOT NULL REFERENCES private.reward_programs(org),
  title text NOT NULL CHECK(length(btrim(title)) BETWEEN 1 AND 200),
  cost integer NOT NULL CHECK(cost BETWEEN 0 AND 1000000),
  starts date NOT NULL,
  ends date NOT NULL CHECK(ends>=starts),
  capacity integer NOT NULL CHECK(capacity BETWEEN 1 AND 100000),
  purchase_required boolean NOT NULL,
  UNIQUE(org,id)
);
CREATE TABLE private.reward_ledger (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  org uuid NOT NULL,
  member uuid NOT NULL,
  event_key text NOT NULL,
  points bigint NOT NULL,
  expires timestamptz,
  offer uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY(org,member) REFERENCES private.reward_members(org,member),
  FOREIGN KEY(org,offer) REFERENCES private.reward_offers(org,id),
  UNIQUE(org,event_key),
  UNIQUE(org,member,offer),
  CHECK((offer IS NULL AND points>0) OR (offer IS NOT NULL AND points<=0))
);
CREATE TABLE private.consumer_profiles (
  member uuid PRIMARY KEY REFERENCES auth.users(id),
  name text NOT NULL CHECK(length(name) BETWEEN 1 AND 100)
);
CREATE TABLE private.consumer_receipts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  member uuid NOT NULL REFERENCES auth.users(id),
  merchant text NOT NULL CHECK(length(merchant) BETWEEN 1 AND 200),
  purchased date NOT NULL,
  cents bigint NOT NULL CHECK(cents BETWEEN 1 AND 99999999),
  digest text NOT NULL CHECK(digest ~ '^[0-9a-f]{64}$'),
  UNIQUE(member,digest)
);
CREATE UNIQUE INDEX receipt_details ON private.consumer_receipts(member,lower(merchant),purchased,cents);
DO $$
DECLARE table_name text;
BEGIN
  FOREACH table_name IN ARRAY ARRAY['reward_programs','reward_members','reward_offers','reward_ledger','consumer_profiles','consumer_receipts']
  LOOP
    EXECUTE format('ALTER TABLE private.%I ENABLE ROW LEVEL SECURITY',table_name);
    EXECUTE format('REVOKE ALL ON private.%I FROM PUBLIC,anon,authenticated,service_role',table_name);
  END LOOP;
END;
$$;

CREATE TABLE private.reward_allocations (
  credit uuid REFERENCES private.reward_ledger(id),
  debit uuid REFERENCES private.reward_ledger(id),
  amount bigint NOT NULL CHECK(amount>0),
  PRIMARY KEY(credit,debit)
);
ALTER TABLE private.reward_allocations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.reward_allocations FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION private.reward_balance(merchant uuid, person uuid) RETURNS bigint
LANGUAGE plpgsql STABLE SET search_path='' AS $$
DECLARE balance bigint;
BEGIN
  SELECT coalesce(sum(l.points-coalesce((SELECT sum(a.amount) FROM private.reward_allocations a
    WHERE a.credit=l.id),0)),0) INTO balance
  FROM private.reward_ledger l WHERE l.org=merchant AND l.member=person AND l.points>0
    AND (l.expires IS NULL OR l.expires>now());
  RETURN balance;
END;
$$;

CREATE FUNCTION public.reward_admin(p_slug text,p_action text,p_data jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE merchant uuid := private.commercial_org(p_slug);
BEGIN
  PERFORM 1 FROM public.organizations WHERE id=merchant FOR UPDATE;
  IF p_action='program' THEN
    INSERT INTO private.reward_programs VALUES(merchant,(p_data->>'rate')::int,
      nullif(p_data->>'days','')::int,(p_data->>'budget')::bigint,(p_data->>'referral')::int)
    ON CONFLICT(org) DO UPDATE SET points_per_dollar=excluded.points_per_dollar,
      expiry_days=excluded.expiry_days,budget=excluded.budget,referral_points=excluded.referral_points
    WHERE excluded.budget >= (SELECT coalesce(sum(points),0) FROM private.reward_ledger WHERE org=merchant AND points>0);
    IF NOT FOUND THEN RAISE EXCEPTION 'Budget already committed'; END IF;
  ELSIF p_action='offer' THEN
    INSERT INTO private.reward_offers(org,title,cost,starts,ends,capacity,purchase_required)
    VALUES(merchant,btrim(p_data->>'title'),(p_data->>'cost')::int,(p_data->>'starts')::date,
      (p_data->>'ends')::date,(p_data->>'capacity')::int,coalesce(p_data->>'purchase'='on',false));
  ELSIF p_action<>'read' THEN RAISE EXCEPTION 'Invalid operation';
  END IF;
  RETURN jsonb_build_object('program',(SELECT to_jsonb(p) FROM private.reward_programs p WHERE org=merchant),
    'issued',(SELECT coalesce(sum(points),0) FROM private.reward_ledger WHERE org=merchant AND points>0),
    'offers',(SELECT coalesce(jsonb_agg(to_jsonb(o)||jsonb_build_object('used',
      (SELECT count(*) FROM private.reward_ledger WHERE offer=o.id))), '[]') FROM private.reward_offers o WHERE org=merchant));
END;
$$;

CREATE FUNCTION public.consumer_portal(p_action text,p_data jsonb) RETURNS jsonb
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
      SELECT * INTO purchase FROM public.commerce_orders WHERE organization_id=merchant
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
           OR (perk.purchase_required AND NOT EXISTS(SELECT 1 FROM public.commerce_orders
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
      'orders',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'date',created_at,'total',total_cents,
        'claimed',EXISTS(SELECT 1 FROM private.reward_ledger WHERE org=m.org AND event_key='order:'||orders.id))),'[]')
        FROM public.commerce_orders orders WHERE organization_id=m.org AND status='confirmed' AND lower(customer_email)=verified_email),
      'offers',(SELECT coalesce(jsonb_agg(to_jsonb(a)),'[]') FROM private.reward_offers a WHERE org=m.org
        AND current_date BETWEEN starts AND ends AND NOT EXISTS(SELECT 1 FROM private.reward_ledger WHERE offer=a.id AND member=person)
        AND (SELECT count(*) FROM private.reward_ledger WHERE offer=a.id)<a.capacity),
      'history',(SELECT coalesce(jsonb_agg(jsonb_build_object('points',l.points,'date',l.created_at,'expires',l.expires,
        'title',coalesce(a.title,split_part(l.event_key,':',1))) ORDER BY l.created_at DESC),'[]')
        FROM private.reward_ledger l LEFT JOIN private.reward_offers a ON a.id=l.offer WHERE l.org=m.org AND l.member=person)
      )),'[]') FROM private.reward_members m JOIN public.organizations o ON o.id=m.org WHERE m.member=person AND m.active));
END;
$$;
REVOKE ALL ON FUNCTION public.consumer_portal(text,jsonb),public.reward_admin(text,text,jsonb) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.consumer_portal(text,jsonb),public.reward_admin(text,text,jsonb) TO authenticated;
INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES('consumer-receipts','consumer-receipts',false,4194304,ARRAY['image/jpeg','image/png','image/webp']);
CREATE POLICY receipt_upload ON storage.objects FOR INSERT TO authenticated
WITH CHECK(bucket_id='consumer-receipts' AND name ~ ('^'||auth.uid()::text||'/[0-9a-f-]{36}$'));
CREATE POLICY receipt_read ON storage.objects FOR SELECT TO authenticated
USING(bucket_id='consumer-receipts' AND (storage.foldername(name))[1]=auth.uid()::text);
CREATE POLICY receipt_cleanup ON storage.objects FOR DELETE TO authenticated
USING(bucket_id='consumer-receipts' AND (storage.foldername(name))[1]=auth.uid()::text);
COMMIT;
