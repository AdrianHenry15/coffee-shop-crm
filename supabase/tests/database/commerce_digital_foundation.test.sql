BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap
WITH SCHEMA extensions;

SET LOCAL search_path = public, extensions;

SELECT no_plan();

-- Synthetic organizations and users.
DO $$
DECLARE
    v_org_a uuid := gen_random_uuid();
    v_org_b uuid := gen_random_uuid();
    v_owner uuid := gen_random_uuid();
    v_member uuid := gen_random_uuid();
    v_outsider uuid := gen_random_uuid();
    v_store_a uuid := gen_random_uuid();
    v_store_b uuid := gen_random_uuid();
    v_template uuid := gen_random_uuid();
    v_version uuid := gen_random_uuid();
    v_item uuid := gen_random_uuid();
    v_product uuid := gen_random_uuid();
    v_variant uuid := gen_random_uuid();
BEGIN
    PERFORM set_config('test.commerce_org_a', v_org_a::text, true);
    PERFORM set_config('test.commerce_org_b', v_org_b::text, true);
    PERFORM set_config('test.commerce_owner', v_owner::text, true);
    PERFORM set_config('test.commerce_member', v_member::text, true);
    PERFORM set_config('test.commerce_outsider', v_outsider::text, true);
    PERFORM set_config('test.commerce_store_a', v_store_a::text, true);
    PERFORM set_config('test.commerce_store_b', v_store_b::text, true);
    PERFORM set_config('test.commerce_item', v_item::text, true);
    PERFORM set_config('test.commerce_product', v_product::text, true);
    PERFORM set_config('test.commerce_variant', v_variant::text, true);

    INSERT INTO auth.users (
        id, email, email_confirmed_at, raw_user_meta_data
    )
    SELECT
        actor.id,
        actor.id::text || '@example.test',
        now(),
        '{"first_name":"Commerce","last_name":"Test"}'::jsonb
    FROM (
        VALUES (v_owner), (v_member), (v_outsider)
    ) AS actor(id);

    INSERT INTO public.organizations (id, name, slug)
    VALUES
        (v_org_a, 'Commerce Test A', 'commerce-a-' || v_org_a),
        (v_org_b, 'Commerce Test B', 'commerce-b-' || v_org_b);

    UPDATE public.organization_subscriptions
    SET plan_id = 'pro', status = 'active'
    WHERE organization_id IN (v_org_a, v_org_b);

    INSERT INTO public.organization_members (
        organization_id, user_id, role, status
    )
    VALUES
        (v_org_a, v_owner, 'owner', 'active'),
        (v_org_a, v_member, 'member', 'active'),
        (v_org_b, v_outsider, 'owner', 'active');

    INSERT INTO public.catalog_templates (
        id, organization_id, name, kind
    )
    VALUES (
        v_template, v_org_a, 'Digital Products', 'product'
    );

    INSERT INTO public.catalog_template_versions (
        id, organization_id, template_id,
        version_number, fields
    )
    VALUES (
        v_version, v_org_a, v_template, 1, '[]'::jsonb
    );

    UPDATE public.catalog_template_versions
    SET status = 'active'
    WHERE id = v_version;

    INSERT INTO public.catalog_items (
        id, organization_id, template_version_id,
        name, slug
    )
    VALUES (
        v_item, v_org_a, v_version,
        'Synthetic Drum Kit', 'synthetic-drum-kit'
    );

    INSERT INTO public.commerce_storefronts (
        id, organization_id, name, slug
    )
    VALUES
        (v_store_a, v_org_a, 'Store A', 'store-a'),
        (v_store_b, v_org_b, 'Store B', 'store-b');

    INSERT INTO public.commerce_products (
        id, organization_id, storefront_id, catalog_item_id
    )
    VALUES (
        v_product, v_org_a, v_store_a, v_item
    );

    INSERT INTO public.commerce_variants (
        id, organization_id, product_id,
        sku, name, fulfillment_type, price_cents
    )
    VALUES (
        v_variant, v_org_a, v_product,
        'DRUM-001', 'Digital Download', 'digital', 1900
    );
END;
$$;


-- Activate the synthetic storefront and product.
UPDATE public.catalog_items
SET status = 'published'
WHERE id = current_setting('test.commerce_item')::uuid;

UPDATE public.commerce_storefronts
SET status = 'active'
WHERE id = current_setting('test.commerce_store_a')::uuid;

UPDATE public.commerce_products
SET status = 'active'
WHERE id = current_setting('test.commerce_product')::uuid;

UPDATE public.commerce_variants
SET status = 'active', availability = 'available'
WHERE id = current_setting('test.commerce_variant')::uuid;


-- Create synthetic purchase and asset identifiers.
SELECT set_config(
    'test.commerce_order',
    private.create_commerce_draft_order(
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_store_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        1,
        'buyer@example.test'
    )::text,
    true
);

SELECT set_config(
    'test.commerce_order_item',
    (
        SELECT id::text
        FROM public.commerce_order_items
        WHERE order_id =
            current_setting('test.commerce_order')::uuid
    ),
    true
);

SELECT set_config(
    'test.commerce_asset_a',
    gen_random_uuid()::text,
    true
);

SELECT set_config(
    'test.commerce_asset_b',
    gen_random_uuid()::text,
    true
);

SELECT set_config(
    'test.commerce_entitlement',
    gen_random_uuid()::text,
    true
);

-- Storage is disabled unless explicitly allocated.
INSERT INTO public.commerce_storage_allocations (
    organization_id
)
VALUES (
    current_setting('test.commerce_org_a')::uuid
);

SELECT is(
    (
        SELECT max_bytes
        FROM public.commerce_storage_allocations
        WHERE organization_id =
            current_setting('test.commerce_org_a')::uuid
    ),
    0::bigint,
    'Default commerce storage allocation is zero'
);

SELECT is(
    (
        SELECT enabled
        FROM public.commerce_storage_allocations
        WHERE organization_id =
            current_setting('test.commerce_org_a')::uuid
    ),
    false,
    'Commerce storage is disabled by default'
);

-- Metadata only. No physical objects are uploaded.
INSERT INTO public.commerce_digital_assets (
    id, organization_id, file_name,
    content_type, size_bytes, sha256
)
VALUES
(
    current_setting('test.commerce_asset_a')::uuid,
    current_setting('test.commerce_org_a')::uuid,
    'synthetic-drum-kit.zip',
    'application/zip',
    150000000,
    repeat('a', 64)
),
(
    current_setting('test.commerce_asset_b')::uuid,
    current_setting('test.commerce_org_b')::uuid,
    'synthetic-recipe.pdf',
    'application/pdf',
    1000000,
    repeat('b', 64)
);

SELECT is(
    (
        SELECT status
        FROM public.commerce_digital_assets
        WHERE id =
            current_setting('test.commerce_asset_a')::uuid
    ),
    'draft'::text,
    'Digital asset metadata remains in draft status'
);

SELECT ok(
    (
        SELECT split_part(object_path, '/', 1)
            = organization_id::text
        FROM public.commerce_digital_assets
        WHERE id =
            current_setting('test.commerce_asset_a')::uuid
    ),
    'Generated object path is tenant scoped'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_digital_assets
       SET status = 'reserved'
       WHERE id =
           current_setting('test.commerce_asset_a')::uuid $$,
    '23514', NULL,
    'Storage reservations cannot activate prematurely'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_digital_assets
       SET status = 'ready'
       WHERE id =
           current_setting('test.commerce_asset_a')::uuid $$,
    '23514', NULL,
    'Unverified assets cannot become ready'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_digital_assets
       SET size_bytes = 1
       WHERE id =
           current_setting('test.commerce_asset_a')::uuid $$,
    '23514', NULL,
    'Asset size cannot be rewritten'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_digital_assets
       SET sha256 = repeat('c', 64)
       WHERE id =
           current_setting('test.commerce_asset_a')::uuid $$,
    '23514', NULL,
    'Asset checksum cannot be rewritten'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_digital_assets
       SET version_number = 2
       WHERE id =
           current_setting('test.commerce_asset_a')::uuid $$,
    '23514', NULL,
    'Existing asset version cannot be rewritten'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_digital_assets
       SET organization_id =
           current_setting('test.commerce_org_b')::uuid
       WHERE id =
           current_setting('test.commerce_asset_a')::uuid $$,
    '23514', NULL,
    'Asset organization identity cannot change'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_digital_assets (
        organization_id, file_name,
        content_type, size_bytes, sha256
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        '../invalid.zip',
        'application/zip',
        1000,
        repeat('a', 64)
    ) $$,
    '23514', NULL,
    'File names cannot contain directory traversal'
);

SELECT lives_ok(
    $$ INSERT INTO public.commerce_variant_assets (
        organization_id, variant_id, asset_id
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        current_setting('test.commerce_asset_a')::uuid
    ) $$,
    'Digital variant can reference its own asset metadata'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_variant_assets (
        organization_id, variant_id, asset_id
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        current_setting('test.commerce_asset_b')::uuid
    ) $$,
    '23503', NULL,
    'Cross-tenant asset mappings are rejected'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_variant_assets (
        organization_id, variant_id, asset_id
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_variant')::uuid,
        current_setting('test.commerce_asset_a')::uuid
    ) $$,
    '23505', NULL,
    'Duplicate asset mappings are rejected'
);

-- Pending entitlement metadata confers no access.
SELECT lives_ok(
    $$ INSERT INTO public.commerce_entitlements (
        id, organization_id, order_item_id, asset_id
    ) VALUES (
        current_setting('test.commerce_entitlement')::uuid,
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_order_item')::uuid,
        current_setting('test.commerce_asset_a')::uuid
    ) $$,
    'Pending entitlement metadata can be recorded'
);

SELECT is(
    (
        SELECT status
        FROM public.commerce_entitlements
        WHERE id =
            current_setting('test.commerce_entitlement')::uuid
    ),
    'pending'::text,
    'Unpaid purchase entitlement remains pending'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_entitlements
       SET status = 'active', activated_at = now()
       WHERE id =
           current_setting('test.commerce_entitlement')::uuid $$,
    '23514', NULL,
    'Unverified purchase cannot activate entitlement'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_entitlements (
        organization_id, order_item_id, asset_id
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_order_item')::uuid,
        current_setting('test.commerce_asset_b')::uuid
    ) $$,
    '23503', NULL,
    'Cross-tenant purchase entitlement is rejected'
);

SELECT throws_ok(
    $$ INSERT INTO public.commerce_entitlements (
        organization_id, order_item_id, asset_id
    ) VALUES (
        current_setting('test.commerce_org_a')::uuid,
        current_setting('test.commerce_order_item')::uuid,
        current_setting('test.commerce_asset_a')::uuid
    ) $$,
    '23505', NULL,
    'Duplicate purchase entitlement is rejected'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_entitlements
       SET asset_id =
           current_setting('test.commerce_asset_b')::uuid
       WHERE id =
           current_setting('test.commerce_entitlement')::uuid $$,
    '23514', NULL,
    'Purchase entitlement asset identity cannot change'
);

SELECT is(
    (
        SELECT count(*)
        FROM storage.buckets
        WHERE id = 'commerce-assets' AND NOT public AND file_size_limit = 52428800
    ),
    1::bigint,
    'Commerce assets use a private bucket with a 50 MiB limit'
);

SELECT ok(
    EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'storage' AND tablename = 'objects'
          AND policyname = 'commerce_assets_no_client_access'
          AND permissive = 'RESTRICTIVE' AND cmd = 'ALL'
          AND roles @> ARRAY['anon','authenticated']::name[]
          AND qual LIKE '%commerce-assets%' AND with_check LIKE '%commerce-assets%'
    ),
    'The private bucket excludes anonymous and authenticated client access'
);

-- Runtime access restrictions.
SET LOCAL ROLE anon;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_digital_assets $$,
    '42501', NULL,
    'Anonymous digital asset access is denied'
);

RESET ROLE;

SET LOCAL ROLE authenticated;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_entitlements $$,
    '42501', NULL,
    'Authenticated entitlement access is denied'
);

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_variant_assets $$,
    '42501', NULL,
    'Authenticated asset mapping access is denied'
);

RESET ROLE;

SET LOCAL ROLE service_role;

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_digital_assets $$,
    '42501', NULL,
    'Direct service-role asset access is denied'
);

SELECT throws_ok(
    $$ SELECT * FROM public.commerce_storage_allocations $$,
    '42501', NULL,
    'Direct service-role allocation access is denied'
);

SELECT throws_ok(
    $$ UPDATE public.commerce_entitlements
       SET status = 'active' $$,
    '42501', NULL,
    'Service role cannot directly activate entitlements'
);

RESET ROLE;

-- Exercise expiry on a real reservation without contacting Stripe or uploading a file.
DO $$
DECLARE
    merchant uuid := current_setting('test.commerce_org_a')::uuid;
    variant uuid := current_setting('test.commerce_variant')::uuid;
    asset public.commerce_digital_assets;
BEGIN
    UPDATE public.commerce_storage_allocations SET enabled=true,max_bytes=2000000 WHERE organization_id=merchant;
    INSERT INTO public.commerce_digital_assets(organization_id,file_name,content_type,size_bytes,sha256)
    VALUES(merchant,'expiry-fixture.pdf','application/pdf',1000,repeat('c',64)) RETURNING * INTO asset;
    UPDATE public.commerce_digital_assets SET status='reserved' WHERE id=asset.id;
    INSERT INTO storage.objects(bucket_id,name,metadata)
    VALUES('commerce-assets',asset.object_path,'{"size":1000}');
    UPDATE public.commerce_digital_assets SET status='ready' WHERE id=asset.id;
    INSERT INTO public.commerce_variant_assets(organization_id,variant_id,asset_id) VALUES(merchant,variant,asset.id);
    PERFORM set_config('test.expiry_key',gen_random_uuid()::text,true);
END;
$$;

SELECT ok(NOT has_function_privilege('authenticated',
    'public.commerce_expire_stripe_checkout(uuid,uuid,uuid,text,text,text,text,bigint)','EXECUTE'),
    'A consumer cannot expire a Stripe checkout');

SET LOCAL ROLE service_role;

SELECT set_config('test.expiry_reservation',public.commerce_prepare_checkout(
    current_setting('test.commerce_org_a')::uuid,current_setting('test.commerce_store_a')::uuid,
    current_setting('test.commerce_variant')::uuid,1,'buyer@example.test',
    current_setting('test.expiry_key')::uuid,'acct_expiry')::text,true);

SELECT lives_ok($$SELECT public.commerce_claim_checkout(
    current_setting('test.commerce_org_a')::uuid,current_setting('test.commerce_store_a')::uuid,
    (current_setting('test.expiry_reservation')::jsonb->>'id')::uuid,'acct_expiry')$$,
    'Claim expiry test reservation');
SELECT lives_ok($$SELECT public.commerce_record_checkout_session(
    current_setting('test.commerce_org_a')::uuid,current_setting('test.commerce_store_a')::uuid,
    (current_setting('test.expiry_reservation')::jsonb->>'id')::uuid,
    (current_setting('test.expiry_reservation')::jsonb->>'operation_key')::uuid,'acct_expiry','cs_test_expiry')$$,
    'Record expiry test session');

SELECT throws_ok($$SELECT public.commerce_expire_stripe_checkout(
    current_setting('test.commerce_org_a')::uuid,(current_setting('test.expiry_reservation')::jsonb->>'order_id')::uuid,
    (current_setting('test.expiry_reservation')::jsonb->>'operation_key')::uuid,
    'acct_expiry','cs_test_other','evt_expiry',repeat('d',64),1900)$$,'P0001',NULL,
    'Cannot expire a different session');
SELECT is(public.commerce_expire_stripe_checkout(
    current_setting('test.commerce_org_a')::uuid,(current_setting('test.expiry_reservation')::jsonb->>'order_id')::uuid,
    (current_setting('test.expiry_reservation')::jsonb->>'operation_key')::uuid,
    'acct_expiry','cs_test_expiry','evt_expiry',repeat('d',64),1900)->>'status','cancelled',
    'Verified expiry cancels the draft');
SELECT is(public.commerce_expire_stripe_checkout(
    current_setting('test.commerce_org_a')::uuid,(current_setting('test.expiry_reservation')::jsonb->>'order_id')::uuid,
    (current_setting('test.expiry_reservation')::jsonb->>'operation_key')::uuid,
    'acct_expiry','cs_test_expiry','evt_expiry',repeat('d',64),1900)->>'status','existing',
    'Expiry delivery is idempotent');
SELECT is(public.commerce_prepare_checkout(
    current_setting('test.commerce_org_a')::uuid,current_setting('test.commerce_store_a')::uuid,
    current_setting('test.commerce_variant')::uuid,1,'buyer@example.test',
    current_setting('test.expiry_key')::uuid,'acct_expiry')->>'status','rejected',
    'Repeating an expired checkout does not create a reservation');

RESET ROLE;

-- Physical checkout, supplier preparation, and partial/full reconciliations are provider-free.
SELECT set_config('test.physical_slug','commerce-a-'||current_setting('test.commerce_org_a'),true);
SELECT set_config('test.physical_id',gen_random_uuid()::text,true);
SELECT set_config('test.physical_key',gen_random_uuid()::text,true);
SELECT set_config('test.physical_email',current_setting('test.commerce_member')||'@example.test',true);
SELECT set_config('test.physical_payload','{"address":{"country":"US","region":"CA","postalCode":"90001",
  "name":"Example Buyer","line1":"1 Test Street","line2":"","city":"Test City"},"quoteOnly":true}',true);

INSERT INTO public.commerce_variants(id,organization_id,product_id,sku,name,fulfillment_type,price_cents)
VALUES(current_setting('test.physical_id')::uuid,current_setting('test.commerce_org_a')::uuid,
  current_setting('test.commerce_product')::uuid,'PHYSICAL-001','Physical Test','print_on_demand',2000);
UPDATE public.commerce_variants SET status='active',availability='available' WHERE id=current_setting('test.physical_id')::uuid;

CREATE FUNCTION pg_temp.physical_checkout(payload jsonb) RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.commerce_physical_checkout(
    current_setting('test.commerce_org_a')::uuid,current_setting('test.commerce_store_a')::uuid,
    current_setting('test.physical_id')::uuid,1,current_setting('test.physical_email'),
    current_setting('test.physical_key')::uuid,'acct_physical',payload);
$$;
CREATE FUNCTION pg_temp.physical_settlement(kind text,ref text,cents bigint) RETURNS void LANGUAGE sql AS $$
  SELECT public.commerce_record_stripe_settlement(current_setting('test.commerce_org_a')::uuid,
    current_setting('test.physical_order')::uuid,'acct_physical','pi_physical',kind,ref,cents,now());
$$;

SET LOCAL ROLE service_role;
SELECT throws_ok($$SELECT pg_temp.physical_checkout(current_setting('test.physical_payload')::jsonb)$$,
  'P0001','Shipping and tax configuration required for destination','Unconfigured taxes and shipping cannot silently quote');
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',current_setting('test.commerce_owner'),true);
SELECT lives_ok($$SELECT public.commerce_destination_rates(current_setting('test.physical_slug'),
  jsonb_build_object('operation','save','storefront',current_setting('test.commerce_store_a'),'region','CA',
    'shipping',500,'tax',800,'taxShipping','on'))$$,'Owner sets explicit destination rates');
SELECT lives_ok($$SELECT public.commercial_edit(current_setting('test.physical_slug'),'supplier',
  '{"name":"Printify fixture","provider":"printify","account":"1234"}')$$,'Add Printify shop');
RESET ROLE;
SELECT set_config('test.physical_supplier',id::text,true) FROM public.commerce_suppliers
WHERE organization_id=current_setting('test.commerce_org_a')::uuid AND provider='printify';
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.commercial_edit(current_setting('test.physical_slug'),'mapping',jsonb_build_object(
  'id',current_setting('test.physical_id'),'supplier',current_setting('test.physical_supplier'),
  'product','printify-test-product','variant','88','cents','900'))$$,'Map published physical variant');
SELECT lives_ok($$SELECT public.reward_admin(current_setting('test.physical_slug'),'program',
  '{"rate":10,"budget":1000,"referral":0}')$$,'Set up test rewards');
SELECT set_config('request.jwt.claim.sub',current_setting('test.commerce_member'),true);
SELECT lives_ok($$SELECT public.consumer_portal('join',jsonb_build_object(
  'slug',current_setting('test.physical_slug'),'consent','on'))$$,'Buyer grants purchase-matching consent');
RESET ROLE;
SELECT set_config('request.jwt.claim.sub','',true);

SET LOCAL ROLE service_role;
SELECT set_config('test.physical_quote',pg_temp.physical_checkout(current_setting('test.physical_payload')::jsonb)::text,true);
SELECT is(current_setting('test.physical_quote')::jsonb,
  '{"subtotalCents":2000,"shippingCents":500,"taxCents":200,"totalCents":2700}'::jsonb,
  'Quotes use published price plus configured shipping and tax');
SELECT is(pg_temp.physical_checkout((current_setting('test.physical_payload')::jsonb-'quoteOnly')||
  '{"quote":{"subtotalCents":1000,"shippingCents":500,"taxCents":200,"totalCents":1700}}')->>'status',
  'quote_changed','Stale total cannot be charged');
SELECT set_config('test.physical_reservation',pg_temp.physical_checkout((current_setting('test.physical_payload')::jsonb-'quoteOnly')||
  jsonb_build_object('quote',current_setting('test.physical_quote')::jsonb))::text,true);
SELECT set_config('test.physical_order',current_setting('test.physical_reservation')::jsonb->>'order_id',true);
SELECT lives_ok($$SELECT public.commerce_claim_checkout(
  current_setting('test.commerce_org_a')::uuid,current_setting('test.commerce_store_a')::uuid,
  (current_setting('test.physical_reservation')::jsonb->>'id')::uuid,'acct_physical')$$,'Claim physical reservation');
SELECT lives_ok($$SELECT public.commerce_record_checkout_session(
  current_setting('test.commerce_org_a')::uuid,current_setting('test.commerce_store_a')::uuid,
  (current_setting('test.physical_reservation')::jsonb->>'id')::uuid,
  (current_setting('test.physical_reservation')::jsonb->>'operation_key')::uuid,'acct_physical','cs_test_physical')$$,
  'Record physical Stripe test session');
SELECT is(public.commerce_confirm_stripe_payment(current_setting('test.commerce_org_a')::uuid,
  current_setting('test.physical_order')::uuid,(current_setting('test.physical_reservation')::jsonb->>'operation_key')::uuid,
  'acct_physical','cs_test_physical','pi_physical','evt_physical',repeat('e',64),2700)->>'status','confirmed',
  'Verified total confirms physical order and prepares fulfillment');
SELECT lives_ok($$SELECT pg_temp.physical_settlement('fee','txn_physical',109)$$,'Record verified processor fee');
RESET ROLE;

SELECT set_config('test.physical_fulfillment',f.id::text,true) FROM public.commerce_fulfillments f
JOIN public.commerce_order_items i ON i.id=f.order_item_id WHERE i.order_id=current_setting('test.physical_order')::uuid;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',current_setting('test.commerce_owner'),true);
SELECT is(public.commerce_fulfillment_action(current_setting('test.physical_slug'),
  current_setting('test.physical_fulfillment')::uuid,'printify','{}')->'order'->'line_items'->0->>'variant_id','88',
  'Printify payload uses the mapping snapshot');
SELECT set_config('request.jwt.claim.sub',current_setting('test.commerce_outsider'),true);
SELECT throws_ok($$SELECT public.commerce_fulfillment_action(current_setting('test.physical_slug'),
  current_setting('test.physical_fulfillment')::uuid,'printify','{}')$$,'42501',NULL,'Other merchants cannot retrieve shipping addresses');
SELECT set_config('request.jwt.claim.sub',current_setting('test.commerce_member'),true);
SELECT throws_ok($$SELECT public.consumer_portal('earn',jsonb_build_object('slug',current_setting('test.physical_slug'),
  'id',current_setting('test.physical_order')))$$,'42501','Test purchase rewards are unavailable',
  'Confirmed sandbox purchase does not earn points without a test merchant grant');
RESET ROLE;
INSERT INTO private.commerce_test_reward_merchants VALUES(current_setting('test.commerce_org_a')::uuid);
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.consumer_portal('earn',jsonb_build_object('slug',current_setting('test.physical_slug'),
  'id',current_setting('test.physical_order')))$$,'Claim points on the paid merchandise subtotal');
SELECT is(public.consumer_portal('read','{}')->'programs'->0->>'balance','200','Shipping and tax do not earn points');
RESET ROLE;
SELECT set_config('request.jwt.claim.sub','',true);

SET LOCAL ROLE service_role;
SELECT lives_ok($$SELECT pg_temp.physical_settlement('refund','re_partial',1350)$$,'Reconcile partial refund');
SELECT lives_ok($$SELECT pg_temp.physical_settlement('refund','re_partial',1350)$$,'Retry refund safely');
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',current_setting('test.commerce_member'),true);
SELECT is(public.consumer_portal('read','{}')->'programs'->0->>'balance','100','Partial refund reverses points proportionally');
SELECT is(public.consumer_portal('read','{}')->'programs'->0->'orders'->0->>'status','partially_refunded',
  'History labels a partial refund');
RESET ROLE;
SELECT set_config('request.jwt.claim.sub','',true);

SET LOCAL ROLE service_role;
SELECT lives_ok($$SELECT pg_temp.physical_settlement('refund','re_balance',1350)$$,'Reconcile remaining refund');
SELECT throws_ok($$SELECT pg_temp.physical_settlement('refund','re_excess',1)$$,'P0001',NULL,'Refunds cannot exceed payment');
RESET ROLE;
SELECT is((SELECT status FROM public.commerce_fulfillments WHERE id=current_setting('test.physical_fulfillment')::uuid),
  'cancelled','Full refund cancels unshipped fulfillment');
SET LOCAL ROLE service_role;
SELECT lives_ok($$SELECT public.commerce_record_printify_settlement(
  current_setting('test.physical_fulfillment')::uuid,current_setting('test.commerce_org_a')::uuid,
  '1234','synthetic-supplier-order',1500,'{"carrier":"USPS","tracking":"SYNTHETIC"}')$$,
  'Reconcile an existing supplier cost and tracking even when payment was refunded');
SELECT lives_ok($$SELECT public.commerce_record_printify_settlement(
  current_setting('test.physical_fulfillment')::uuid,current_setting('test.commerce_org_a')::uuid,
  '1234','synthetic-supplier-order',1500,'{"carrier":"USPS","tracking":"SYNTHETIC"}')$$,
  'Supplier synchronization does not duplicate the cost or shipment');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.commerce_shipments WHERE fulfillment_id=current_setting('test.physical_fulfillment')::uuid),
  1::bigint,'Only one supplier shipment is recorded');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',current_setting('test.commerce_member'),true);
SELECT is(public.consumer_portal('read','{}')->'programs'->0->>'balance','0','Full refund reverses all remaining points');
SELECT is(public.consumer_portal('read','{}')->'programs'->0->'orders'->0->>'status','refunded','Full refund remains in history');
SELECT set_config('request.jwt.claim.sub',current_setting('test.commerce_owner'),true);
SELECT is((SELECT count(*) FROM jsonb_array_elements(public.financial_report(current_setting('test.physical_slug'),
  current_date,current_date)->'rows') r WHERE r->>'state'='test' AND r->>'kind' IN ('commerce','refund','fee','supplier')),
  5::bigint,'Payment, supplier cost, fee and two refunds appear only as test transactions');
RESET ROLE;

-- Two independent website credentials on distinct storefronts of the same merchant.
DO $$
DECLARE
  tenant uuid := current_setting('test.commerce_org_a')::uuid;
  first_store uuid := current_setting('test.commerce_store_a')::uuid;
  other_store uuid := gen_random_uuid();
  other_product uuid := gen_random_uuid();
  other_variant uuid := gen_random_uuid();
  first_connection uuid := gen_random_uuid();
  other_connection uuid := gen_random_uuid();
BEGIN
  PERFORM set_config('test.checkout_first_connection',first_connection::text,true);
  PERFORM set_config('test.checkout_other_variant',other_variant::text,true);
  PERFORM set_config('test.checkout_other_store',other_store::text,true);
  PERFORM set_config('test.checkout_other_connection',other_connection::text,true);
  INSERT INTO public.catalog_website_connections(id,organization_id,name,api_key_hash,enabled)
  VALUES(first_connection,tenant,'Site A',repeat('1',64),true),
    (other_connection,tenant,'Site B',repeat('2',64),true);
  INSERT INTO public.commerce_storefronts(id,organization_id,name,slug)
  VALUES(other_store,tenant,'Store B','second-store');
  UPDATE public.commerce_storefronts SET status='active' WHERE id=other_store;
  INSERT INTO public.commerce_products(id,organization_id,storefront_id,catalog_item_id)
  VALUES(other_product,tenant,other_store,current_setting('test.commerce_item')::uuid);
  UPDATE public.commerce_products SET status='active' WHERE id=other_product;
  INSERT INTO public.commerce_variants(id,organization_id,product_id,name,sku,price_cents,fulfillment_type,attributes)
  VALUES(other_variant,tenant,other_product,'Other t-shirt','OTHER01',2500,'manual','{"brand":"Site B"}');
  UPDATE public.commerce_variants SET status='active',availability='available' WHERE id=other_variant;
  UPDATE public.commerce_variants SET attributes=attributes||'{"brand":"Site A"}'
  WHERE id=current_setting('test.physical_id')::uuid;
  INSERT INTO private.commerce_website_scopes(connection_id,organization_id,storefront_id,brand,key_hash)
  VALUES(first_connection,tenant,first_store,'Site A',repeat('3',64)),
    (other_connection,tenant,other_store,'Site B',repeat('4',64));
  INSERT INTO private.commerce_website_checkout_keys(key_hash,connection_id,organization_id,storefront_id,brand,
    provider_account_ref,success_url,cancel_url)
  VALUES(repeat('5',64),first_connection,tenant,first_store,'Site A','acct_first','https://a.example.test/success','https://a.example.test/cancel'),
    (repeat('6',64),other_connection,tenant,other_store,'Site B','acct_other','https://b.example.test/success','https://b.example.test/cancel');
  INSERT INTO private.commerce_website_checkout_approvals(connection_id,organization_id,storefront_id,brand,
    provider_account_ref,success_url,cancel_url)
  SELECT connection_id,organization_id,storefront_id,brand,provider_account_ref,success_url,cancel_url
  FROM private.commerce_website_checkout_keys WHERE connection_id IN (first_connection,other_connection);
END;
$$;

SET LOCAL ROLE service_role;
SELECT is(commerce_resolve_website_checkout(repeat('5',64),current_setting('test.physical_id')::uuid)->>'providerAccountRef',
  'acct_first','Website A resolves its configured Stripe test account');
SELECT is(commerce_resolve_website_checkout(repeat('6',64),current_setting('test.checkout_other_variant')::uuid)->>'storefrontId',
  current_setting('test.checkout_other_store'),'Website B resolves its own storefront in the same organization');
SELECT is(commerce_resolve_website_checkout(repeat('5',64),current_setting('test.checkout_other_variant')::uuid),
  NULL::jsonb,'A credential cannot cross storefronts even within its own tenant');
SELECT is(commerce_resolve_website_checkout(repeat('3',64),current_setting('test.physical_id')::uuid),
  NULL::jsonb,'Read key cannot authorize checkout');
SELECT is(commerce_read_products(repeat('4',64),NULL,0)->'products'->0->'variants'->0->>'id',
  current_setting('test.checkout_other_variant'),'Catalog returns the scoped checkout variant ID');
RESET ROLE;
UPDATE private.commerce_website_checkout_keys SET revoked_at=now() WHERE key_hash=repeat('5',64);
UPDATE public.catalog_website_connections SET enabled=false WHERE id=current_setting('test.checkout_other_connection')::uuid;
SET LOCAL ROLE service_role;
SELECT is(commerce_resolve_website_checkout(repeat('5',64),current_setting('test.physical_id')::uuid),
  NULL::jsonb,'Revocation disables checkout');
SELECT is(commerce_resolve_website_checkout(repeat('6',64),current_setting('test.checkout_other_variant')::uuid),
  NULL::jsonb,'Disabling the website connection disables checkout');
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',current_setting('test.commerce_outsider'),true);
SELECT throws_ok($$SELECT commerce_manage_website_connection('commerce-b-'||current_setting('test.commerce_org_b'),
  'checkout-rotate',jsonb_build_object('connection',current_setting('test.checkout_first_connection')))$$,
  '42501',NULL,'A merchant cannot rotate another tenant’s credential');
SELECT set_config('request.jwt.claim.sub',current_setting('test.commerce_owner'),true);
DO $$
DECLARE
  result jsonb;
  options jsonb := jsonb_build_object('connection',current_setting('test.checkout_first_connection'));
BEGIN
  result := commerce_manage_website_connection(current_setting('test.physical_slug'),'read-rotate',options);
  IF coalesce(result->>'credential','') !~ '^commerce_read_[a-f0-9]{64}$' THEN RAISE EXCEPTION 'Invalid feed token'; END IF;
  PERFORM set_config('test.rotated_feed',encode(sha256(convert_to(result->>'credential','UTF8')),'hex'),true);
  result := commerce_manage_website_connection(current_setting('test.physical_slug'),'checkout-rotate',options);
  IF coalesce(result->>'credential','') !~ '^commerce_test_[a-f0-9]{64}$' THEN RAISE EXCEPTION 'Invalid checkout token'; END IF;
  PERFORM set_config('test.rotated_checkout',encode(sha256(convert_to(result->>'credential','UTF8')),'hex'),true);
END;
$$;
SELECT ok(NOT (commerce_manage_website_connection(current_setting('test.physical_slug'),'read','{}') ? 'credential'),
  'Connection status never reveals a previously generated key');
SELECT lives_ok($$SELECT commerce_manage_website_connection(current_setting('test.physical_slug'),'read-revoke',
  jsonb_build_object('connection',current_setting('test.checkout_first_connection')))$$,'Owner can revoke just the feed key');
RESET ROLE;

SET LOCAL ROLE service_role;
SELECT is(commerce_read_products(current_setting('test.rotated_feed'),NULL,0),NULL::jsonb,'Revoked feed credential is rejected');
SELECT is(commerce_resolve_website_checkout(current_setting('test.rotated_checkout'),current_setting('test.physical_id')::uuid)->>'providerAccountRef',
  'acct_first','Revoking feed access does not revoke the approved test checkout');
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT commerce_manage_website_connection(current_setting('test.physical_slug'),'configure',
  jsonb_build_object('connection',current_setting('test.checkout_first_connection'),'storefront',current_setting('test.commerce_store_a'),
    'brand','Replacement brand'))$$,'Owner may change the merchandising scope');
SELECT throws_ok($$SELECT commerce_manage_website_connection(current_setting('test.physical_slug'),'checkout-rotate',
  jsonb_build_object('connection',current_setting('test.checkout_first_connection')))$$,'P0001',NULL,
  'Changed scope requires fresh payment approval');
SELECT throws_ok($$SELECT commerce_destination_rates(current_setting('test.physical_slug'),
  jsonb_build_object('operation','save','storefront',current_setting('test.commerce_store_a'),'region','ZZ','shipping',0,'tax',0))$$,
  'P0001','Choose a supported US destination','Unsupported destination cannot be configured');
RESET ROLE;
SET LOCAL ROLE service_role;
SELECT is(commerce_resolve_website_checkout(current_setting('test.rotated_checkout'),current_setting('test.physical_id')::uuid),
  NULL::jsonb,'Changing scope revokes its previous test checkout credential');
RESET ROLE;

UPDATE private.commerce_website_checkout_approvals SET success_url='https://b.example.test/updated'
WHERE connection_id=current_setting('test.checkout_other_connection')::uuid;
SELECT ok((SELECT revoked_at IS NOT NULL FROM private.commerce_website_checkout_keys WHERE key_hash=repeat('6',64)),
  'Changing an operator approval permanently retires the old key');
SELECT * FROM finish();

ROLLBACK;
