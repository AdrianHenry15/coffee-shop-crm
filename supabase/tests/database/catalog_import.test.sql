BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(25);

RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '', true);
SELECT set_config('request.jwt.claims', '{}', true);

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_member uuid := gen_random_uuid();
  v_outsider uuid := gen_random_uuid();
  v_org uuid := gen_random_uuid();
  v_other_org uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (
    id, instance_id, aud, role, email,
    encrypted_password, email_confirmed_at
  )
  SELECT
    id,
    '00000000-0000-0000-0000-000000000000',
    'authenticated',
    'authenticated',
    'import-' || id::text || '@test.local',
    '',
    now()
  FROM unnest(ARRAY[v_owner, v_member, v_outsider]) AS users(id);

  INSERT INTO public.organizations (id, name, slug)
  VALUES
    (v_org, 'Import Test', 'import-' || v_org::text),
    (
      v_other_org,
      'Other Import Workspace',
      'import-' || v_other_org::text
    );

      -- Allow the owner and member fixtures within normal plan limits.
  UPDATE public.organization_subscriptions
  SET plan_id = 'starter'
  WHERE organization_id = v_org;

  INSERT INTO public.organization_members (
    organization_id, user_id, role, status
  )
  VALUES
    (v_org, v_owner, 'owner', 'active'),
    (v_org, v_member, 'member', 'active'),
    (v_other_org, v_outsider, 'owner', 'active');

  PERFORM set_config('test.import_owner', v_owner::text, true);
  PERFORM set_config('test.import_member', v_member::text, true);
  PERFORM set_config('test.import_outsider', v_outsider::text, true);
  PERFORM set_config('test.import_org', v_org::text, true);
  PERFORM set_config('test.import_other_org', v_other_org::text, true);

  PERFORM set_config(
    'test.import_template',
    jsonb_build_object(
      'key', 'standard',
      'name', 'Import Equipment',
      'kind', 'product',
      'fields', '[]'::jsonb
    )::text,
    true
  );

  PERFORM set_config(
    'test.import_item',
    jsonb_build_object(
      'sourceId', 'equipment-1',
      'templateKey', 'standard',
      'name', 'Imported equipment',
      'slug', 'equipment-1',
      'summary', 'Imported summary',
      'status', 'draft',
      'price_mode', 'quote',
      'price_cents', NULL,
      'currency', 'USD',
      'attributes', '{}'::jsonb,
      'sections', jsonb_build_array(
        jsonb_build_object(
          'title', 'Description',
          'kind', 'text',
          'content', jsonb_build_object('text', 'Full description')
        )
      ),
      'images', jsonb_build_array(
        jsonb_build_object(
          'contentType', 'image/webp',
          'sha256', repeat('a', 64),
          'altText', 'Equipment image'
        )
      )
    )::text,
    true
  );
END;
$$;

CREATE FUNCTION pg_temp.import_fixture(
  p_item jsonb DEFAULT NULL,
  p_template jsonb DEFAULT NULL,
  p_org uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
AS $$
  SELECT public.import_catalog_draft(
    coalesce(p_org, current_setting('test.import_org')::uuid),
    'catalog-regression-v1',
    coalesce(
      p_template,
      current_setting('test.import_template')::jsonb
    ),
    coalesce(
      p_item,
      current_setting('test.import_item')::jsonb
    )
  );
$$;

-- 1–3: RPC grants.
SELECT ok(
  NOT has_function_privilege(
    'anon',
    'public.import_catalog_draft(uuid,text,jsonb,jsonb)',
    'EXECUTE'
  ),
  'Anonymous users cannot execute catalog imports'
);

SELECT ok(
  NOT has_function_privilege(
    'service_role',
    'public.import_catalog_draft(uuid,text,jsonb,jsonb)',
    'EXECUTE'
  ),
  'Service role has no direct import execution grant'
);

SELECT ok(
  has_function_privilege(
    'authenticated',
    'public.import_catalog_draft(uuid,text,jsonb,jsonb)',
    'EXECUTE'
  ),
  'Authenticated users can call the guarded import RPC'
);

SET LOCAL ROLE authenticated;

-- 4: No identity.
SELECT throws_ok(
  $$ SELECT pg_temp.import_fixture() $$,
  '42501',
  'Catalog management access required',
  'An authenticated user identity is required'
);

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.import_owner'),
  true
);

-- 5: Owner still needs legal acceptance.
SELECT throws_ok(
  $$ SELECT pg_temp.import_fixture() $$,
  '42501',
  'Current legal acceptance is required',
  'Owners must accept current legal documents'
);

RESET ROLE;

INSERT INTO private.account_legal_acceptances (
  user_id, terms_version, privacy_version, source
)
SELECT
  id,
  '2026-11-03',
  '2026-11-03',
  'authenticated_acceptance'
FROM unnest(
  ARRAY[
    current_setting('test.import_owner')::uuid,
    current_setting('test.import_member')::uuid,
    current_setting('test.import_outsider')::uuid
  ]
) AS users(id);

SET LOCAL ROLE authenticated;

-- 6: Import through actual authenticated permissions.
SELECT lives_ok(
  $$ SELECT pg_temp.import_fixture() $$,
  'An owner can import a complete draft'
);

SELECT set_config(
  'test.import_item_id',
  (
    SELECT id::text
    FROM public.catalog_items
    WHERE organization_id = current_setting('test.import_org')::uuid
      AND slug = 'equipment-1'
  ),
  true
);

-- 7–10: Retry returns the same item without duplicates.
SELECT is(
  pg_temp.import_fixture(),
  current_setting('test.import_item_id')::uuid,
  'Retry returns the original item ID'
);

SELECT is(
  (
    SELECT count(*)
    FROM public.catalog_items
    WHERE organization_id = current_setting('test.import_org')::uuid
  ),
  1::bigint,
  'Retry does not duplicate items'
);

SELECT is(
  (
    SELECT count(*)
    FROM public.catalog_item_sections
    WHERE item_id = current_setting('test.import_item_id')::uuid
  ),
  1::bigint,
  'Retry does not duplicate sections'
);

SELECT is(
  (
    SELECT count(*)
    FROM public.catalog_item_images
    WHERE item_id = current_setting('test.import_item_id')::uuid
  ),
  1::bigint,
  'Retry does not duplicate image reservations'
);

-- 11: Same source ID with changed content is rejected.
SELECT throws_ok(
  $$
    SELECT pg_temp.import_fixture(
      current_setting('test.import_item')::jsonb ||
      '{"name":"Changed import payload"}'::jsonb
    )
  $$,
  '22023',
  'This source item was already imported with different content',
  'Changed retry content is rejected'
);

-- 12: Another product cannot silently change a shared template.
SELECT throws_ok(
  $$
    SELECT pg_temp.import_fixture(
      current_setting('test.import_item')::jsonb ||
      '{"sourceId":"equipment-2","slug":"equipment-2"}'::jsonb,
      current_setting('test.import_template')::jsonb ||
      '{
        "fields":[{
          "key":"model",
          "label":"Model",
          "type":"text",
          "required":false
        }]
      }'::jsonb
    )
  $$,
  '22023',
  'Imported template definitions have changed',
  'Shared template changes are rejected'
);

-- 13: Existing slugs are protected.
SELECT throws_ok(
  $$
    SELECT pg_temp.import_fixture(
      current_setting('test.import_item')::jsonb ||
      '{"sourceId":"different-source-id"}'::jsonb
    )
  $$,
  '23505',
  NULL,
  'A different source cannot overwrite an existing slug'
);

-- 14: Fail after template, item, and section creation.
SELECT throws_ok(
  $$
    SELECT pg_temp.import_fixture(
      current_setting('test.import_item')::jsonb ||
      '{
        "sourceId":"rollback-item",
        "slug":"rollback-item",
        "templateKey":"rollback_template",
        "images":[{
          "contentType":"image/webp",
          "sha256":"invalid",
          "altText":"Invalid image"
        }]
      }'::jsonb,
      current_setting('test.import_template')::jsonb ||
      '{
        "key":"rollback_template",
        "name":"Rollback Template"
      }'::jsonb
    )
  $$,
  '22023',
  'Invalid imported image',
  'Invalid image causes the complete operation to fail'
);

-- 15–18: Verify atomic rollback.
SELECT is(
  (
    SELECT count(*)
    FROM public.catalog_items
    WHERE organization_id = current_setting('test.import_org')::uuid
      AND slug = 'rollback-item'
  ),
  0::bigint,
  'Failed import leaves no item'
);

SELECT is(
  (
    SELECT count(*)
    FROM public.catalog_templates
    WHERE organization_id = current_setting('test.import_org')::uuid
      AND name = 'Rollback Template'
  ),
  0::bigint,
  'Failed import leaves no new template'
);

SELECT is(
  (
    SELECT count(*)
    FROM public.catalog_item_sections
    WHERE organization_id = current_setting('test.import_org')::uuid
  ),
  1::bigint,
  'Failed import leaves no extra sections'
);

RESET ROLE;

SELECT is(
  (
    SELECT count(*)
    FROM private.catalog_import_items
    WHERE organization_id = current_setting('test.import_org')::uuid
      AND source_id = 'rollback-item'
  ),
  0::bigint,
  'Failed import leaves no success receipt'
);

SET LOCAL ROLE authenticated;

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.import_outsider'),
  true
);

-- 19: Owning another workspace does not grant access.
SELECT throws_ok(
  $$ SELECT pg_temp.import_fixture() $$,
  '42501',
  'Catalog management access required',
  'Outsiders cannot import into this workspace'
);

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.import_member'),
  true
);

-- 20: Ordinary members cannot manage the catalog.
SELECT throws_ok(
  $$ SELECT pg_temp.import_fixture() $$,
  '42501',
  'Catalog management access required',
  'Ordinary members cannot import products'
);

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.import_owner'),
  true
);

-- 21: The original owner cannot target the other workspace.
SELECT throws_ok(
  $$
    SELECT pg_temp.import_fixture(
      p_org => current_setting('test.import_other_org')::uuid
    )
  $$,
  '42501',
  'Catalog management access required',
  'Workspace ownership does not cross tenant boundaries'
);

-- 22: Private receipts remain inaccessible.
SELECT throws_ok(
  $$ SELECT * FROM private.catalog_import_items $$,
  '42501',
  NULL,
  'Authenticated users cannot directly read import receipts'
);

-- 23–25: Retrying does not overwrite subsequent CRM edits.
SELECT lives_ok(
  $$
    UPDATE public.catalog_items
    SET name = 'Edited in CRM'
    WHERE id = current_setting('test.import_item_id')::uuid
  $$,
  'Owner can edit the imported draft'
);

SELECT is(
  pg_temp.import_fixture(),
  current_setting('test.import_item_id')::uuid,
  'Retry after editing still returns the original item'
);

SELECT is(
  (
    SELECT name
    FROM public.catalog_items
    WHERE id = current_setting('test.import_item_id')::uuid
  ),
  'Edited in CRM',
  'Retry preserves subsequent CRM edits'
);

RESET ROLE;

SELECT * FROM finish();
ROLLBACK;