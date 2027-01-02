BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path=public,extensions;
SELECT plan(31);
DO $$
DECLARE org uuid := gen_random_uuid();
  person uuid := gen_random_uuid();
  visitor uuid := gen_random_uuid();
BEGIN
  PERFORM set_config('test.slug','commercial-'||org,true);
  PERFORM set_config('test.owner',person::text,true);
  PERFORM set_config('test.visitor',visitor::text,true);
  INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data)
  SELECT actor,actor||'@example.test',now(),'{"first_name":"Test","last_name":"User"}'
  FROM unnest(ARRAY[person,visitor]) actor;
  INSERT INTO public.organizations(id,name,slug) VALUES(org,'Commercial test',current_setting('test.slug'));
  UPDATE public.organization_subscriptions SET status='active',plan_id='pro' WHERE organization_id=org;
  INSERT INTO public.organization_members(organization_id,user_id,role,status) VALUES(org,person,'owner','active');
END;
$$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',current_setting('test.owner'),true);
SELECT lives_ok($$SELECT commercial_edit(current_setting('test.slug'),'store','{"name":"Store","slug":"store"}')$$,'Create draft');
SELECT is(commercial_store(current_setting('test.slug'))->'stores'->0->>'status','draft','No automatic publication');
SELECT lives_ok($$SELECT reward_admin(current_setting('test.slug'),'program','{"rate":1,"budget":100,"referral":5}')$$,'Program');
SELECT lives_ok($$SELECT reward_admin(current_setting('test.slug'),'offer',jsonb_build_object('title','Free offer','starts',current_date,'ends',current_date,'capacity',1,'cost',0))$$,'Free offer');
SELECT is(consumer_discover_perks(''), '[]'::jsonb, 'Discovery defaults to private');
SELECT lives_ok($$SELECT reward_admin(current_setting('test.slug'),'discovery','{"enabled":"on"}')$$,'Owner opts into discovery');
SELECT lives_ok($$SELECT financial_record(current_setting('test.slug'),jsonb_build_object('date',current_date,'kind','income','state','actual','reference','sale','category','retail','cents',550))$$,'Record income');
SELECT throws_ok($$SELECT financial_record(current_setting('test.slug'),jsonb_build_object('date',current_date,'kind','income','state','actual','reference','sale','category','retail','cents',550))$$,'23505',NULL,'Duplicate blocked');
SELECT lives_ok($$SELECT financial_record(current_setting('test.slug'),jsonb_build_object('date',current_date,'kind','transfer','state','actual','reference','move','category','bank','cents',300))$$,'Record transfer');
SELECT is(financial_report(current_setting('test.slug'),current_date,current_date)->'months'->0->>'net','550','Transfer excluded');
SELECT set_config('request.jwt.claim.sub',current_setting('test.visitor'),true);
SELECT is(consumer_discover_perks('')->0->>'slug',current_setting('test.slug'),'Discovery shows opted-in merchant');
SELECT is(consumer_discover_perks('')->0->'offers'->0->>'title','Free offer','Discovery shows active offer before enrollment');
SELECT throws_ok($$SELECT reward_admin(current_setting('test.slug'),'discovery','{}')$$,'42501',NULL,'Consumer cannot change merchant visibility');
SELECT throws_ok($$SELECT commercial_store(current_setting('test.slug'))$$,'42501',NULL,'Other user cannot inspect orders');
SELECT throws_ok($$SELECT financial_report(current_setting('test.slug'),current_date,current_date)$$,'42501',NULL,'Other user cannot inspect finances');
SELECT throws_ok($$SELECT reward_admin(current_setting('test.slug'),'read','{}')$$,'42501',NULL,'Other user cannot manage rewards');
SELECT throws_ok($$SELECT consumer_portal('join',jsonb_build_object('slug',current_setting('test.slug')))$$,'P0001',NULL,'Consent required');
SELECT lives_ok($$SELECT consumer_portal('join',jsonb_build_object('slug',current_setting('test.slug'),'consent','on'))$$,'Consumer joins');
SELECT is(jsonb_array_length(consumer_portal('read','{}')->'programs'->0->'offers'),1,'Offer visible');
SELECT set_config('test.offer',consumer_portal('read','{}')->'programs'->0->'offers'->0->>'id',true);
SELECT lives_ok($$SELECT consumer_portal('redeem',jsonb_build_object('slug',current_setting('test.slug'),
  'id',current_setting('test.offer')))$$,'Redeem free perk');
SELECT lives_ok($$SELECT consumer_portal('redeem',jsonb_build_object('slug',current_setting('test.slug'),
  'id',current_setting('test.offer')))$$,'Retry redemption');
SELECT is(jsonb_array_length(consumer_portal('read','{}')->'programs'->0->'history'),1,'One redemption');
SELECT set_config('request.jwt.claim.sub',current_setting('test.owner'),true);
SELECT lives_ok($$SELECT financial_record(current_setting('test.slug'),jsonb_build_object('date',current_date,'kind','income','state','projected','reference','monthly','category','service','cents',100,'until',current_date+62))$$,'Monthly forecast');
SELECT is((SELECT sum((m->>'projected')::int) FROM jsonb_array_elements(financial_report(current_setting('test.slug'),current_date,current_date+62)->'months') m),300::bigint,'Three monthly projections');
SELECT lives_ok($$SELECT financial_record(current_setting('test.slug'),jsonb_build_object('date',current_date,'kind','expense','state','projected','reference','rent forecast','category','rent','cents',200,'until',current_date+62))$$,'Monthly expense forecast');
SELECT is((SELECT sum((m->>'projected_costs')::int) FROM jsonb_array_elements(financial_report(current_setting('test.slug'),current_date,current_date+62)->'months') m),600::bigint,'Three monthly expense projections');
SELECT is((SELECT sum((m->>'net')::int) FROM jsonb_array_elements(financial_report(current_setting('test.slug'),current_date,current_date+62)->'months') m),550::bigint,'Forecast expenses stay outside actual profit');
SELECT throws_ok($$SELECT commercial_shipping(current_setting('test.slug'),gen_random_uuid(),'shipped','carrier','track')$$,'P0001',NULL,'Cannot ship an unknown preview');
SELECT throws_ok($$SELECT commercial_edit(current_setting('test.slug'),'publish',jsonb_build_object('id',gen_random_uuid()))$$,'P0001',NULL,'No publication of unknown product');
SELECT is(consumer_downloads(gen_random_uuid()),'[]'::jsonb,'No download without entitlement');
SELECT throws_ok($$SELECT commerce_read_perks(repeat('a',64))$$,'42501',NULL,'Website scope requires server access');
SELECT * FROM finish();
ROLLBACK;
