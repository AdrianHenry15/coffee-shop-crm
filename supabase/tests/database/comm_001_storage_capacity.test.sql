BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(20);

RESET ROLE;
SELECT set_config('request.jwt.claim.sub', '', true);
SELECT set_config('request.jwt.claims', '{}', true);

-- Small limits make the boundary tests fast.
-- Everything in this file rolls back.
UPDATE private.catalog_capacity_limits
SET
  max_templates = 2,
  max_versions_per_template = 2,
  max_items = 2,
  max_image_slots = 20,
  max_sections_per_item = 2
WHERE plan_id = 'free';

-- =========================================================
-- Isolated fixtures
-- =========================================================

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_outsider uuid := gen_random_uuid();
  v_org uuid := gen_random_uuid();
  v_template uuid := gen_random_uuid();
  v_version uuid := gen_random_uuid();
  v_item uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (
    id, instance_id, aud, role, email,
    encrypted_password, email_confirmed_at
  )
  VALUES
    (
      v_owner,
      '00000000-0000-0000-0000-000000000000',
      'authenticated',
      'authenticated',
      'capacity-owner-' || v_owner::text || '@example.com',
      '',
      now()
    ),
    (
      v_outsider,
      '00000000-0000-0000-0000-000000000000',
      'authenticated',
      'authenticated',
      'capacity-outsider-' || v_outsider::text || '@example.com',
      '',
      now()
    );

  INSERT INTO public.organizations (id, name, slug)
  VALUES (
    v_org,
    'Catalog Capacity Test',
    'capacity-' || v_org::text
  );

  INSERT INTO public.organization_members (
    organization_id, user_id, role, status
  )
  VALUES (v_org, v_owner, 'owner', 'active');

  INSERT INTO public.catalog_templates (
    id, organization_id, name, kind
  )
  VALUES (v_template, v_org, 'Capacity Template', 'product');

  INSERT INTO public.catalog_template_versions (
    id, organization_id, template_id, version_number, fields
  )
  VALUES (v_version, v_org, v_template, 1, '[]'::jsonb);

  UPDATE public.catalog_template_versions
  SET status = 'active'
  WHERE id = v_version;

  INSERT INTO public.catalog_items (
    id, organization_id, template_version_id, name, slug
  )
  VALUES (
    v_item,
    v_org,
    v_version,
    'First capacity item',
    'first-capacity-item'
  );

  PERFORM set_config('test.capacity_owner', v_owner::text, true);
  PERFORM set_config('test.capacity_outsider', v_outsider::text, true);
  PERFORM set_config('test.capacity_org', v_org::text, true);
  PERFORM set_config('test.capacity_template', v_template::text, true);
  PERFORM set_config('test.capacity_version', v_version::text, true);
  PERFORM set_config('test.capacity_item', v_item::text, true);
  PERFORM set_config(
    'test.capacity_second_item',
    gen_random_uuid()::text,
    true
  );
END;
$$;


-- Storage capacity regression tests.

UPDATE private.commercial_storage_limits
SET max_bytes = 10485760
WHERE plan_id = 'free';

SELECT is(
    private.get_catalog_storage_limit(
        current_setting('test.capacity_org')::uuid
    ),
    10485760::bigint,
    'Free storage limit resolves correctly'
);

SELECT is(
    private.get_catalog_storage_bytes_used(
        current_setting('test.capacity_org')::uuid
    ),
    0::bigint,
    'New organization has no storage usage'
);

SELECT lives_ok(
    $$
    INSERT INTO public.catalog_item_images (
        organization_id, item_id, file_extension
    )
    VALUES (
        current_setting('test.capacity_org')::uuid,
        current_setting('test.capacity_item')::uuid,
        'jpg'
    )
    $$,
    'First image reservation succeeds'
);

SELECT is(
    private.get_catalog_storage_bytes_used(
        current_setting('test.capacity_org')::uuid
    ),
    5242880::bigint,
    'Unuploaded reservation consumes 5 MiB'
);

SELECT lives_ok(
    $$
    INSERT INTO public.catalog_item_images (
        organization_id, item_id, file_extension
    )
    VALUES (
        current_setting('test.capacity_org')::uuid,
        current_setting('test.capacity_item')::uuid,
        'png'
    )
    $$,
    'Reservation at exact capacity succeeds'
);

SELECT is(
    private.get_catalog_storage_bytes_used(
        current_setting('test.capacity_org')::uuid
    ),
    10485760::bigint,
    'Two reservations consume exact capacity'
);

SELECT throws_ok(
    $$
    INSERT INTO public.catalog_item_images (
        organization_id, item_id, file_extension
    )
    VALUES (
        current_setting('test.capacity_org')::uuid,
        current_setting('test.capacity_item')::uuid,
        'webp'
    )
    $$,
    'P0001',
    'Catalog storage limit reached',
    'Storage capacity rejects additional reservation'
);

SELECT is(
    private.get_catalog_storage_bytes_used(
        current_setting('test.capacity_org')::uuid
    ),
    10485760::bigint,
    'Rejected reservation does not consume capacity'
);

UPDATE private.commercial_storage_limits
SET max_bytes = 5242880
WHERE plan_id = 'free';

SELECT is(
    private.get_catalog_storage_bytes_used(
        current_setting('test.capacity_org')::uuid
    ),
    10485760::bigint,
    'Reduced allowance preserves existing reservations'
);

SELECT throws_ok(
    $$
    INSERT INTO public.catalog_item_images (
        organization_id, item_id, file_extension
    )
    VALUES (
        current_setting('test.capacity_org')::uuid,
        current_setting('test.capacity_item')::uuid,
        'jpg'
    )
    $$,
    'P0001',
    'Catalog storage limit reached',
    'Over-capacity organization cannot reserve more'
);

DELETE FROM public.catalog_item_images
WHERE organization_id =
    current_setting('test.capacity_org')::uuid
  AND file_extension = 'png';

SELECT is(
    private.get_catalog_storage_bytes_used(
        current_setting('test.capacity_org')::uuid
    ),
    5242880::bigint,
    'Removing unused reservation releases capacity'
);

DELETE FROM public.catalog_item_images
WHERE organization_id =
    current_setting('test.capacity_org')::uuid;

SELECT is(
    private.get_catalog_storage_bytes_used(
        current_setting('test.capacity_org')::uuid
    ),
    0::bigint,
    'Removing all unused reservations releases capacity'
);

-- Authenticated storage authorization.

UPDATE private.commercial_storage_limits
SET max_bytes = 5242880
WHERE plan_id = 'free';

SET LOCAL ROLE authenticated;

SELECT set_config(
    'request.jwt.claim.sub',
    current_setting('test.capacity_owner'),
    true
);

SELECT set_config(
    'request.jwt.claims',
    jsonb_build_object(
        'sub', current_setting('test.capacity_owner'),
        'role', 'authenticated'
    )::text,
    true
);

SELECT lives_ok(
    $$
    INSERT INTO public.catalog_item_images (
        organization_id, item_id, file_extension
    )
    VALUES (
        current_setting('test.capacity_org')::uuid,
        current_setting('test.capacity_item')::uuid,
        'jpg'
    )
    $$,
    'Authenticated owner can reserve available storage'
);

SELECT throws_ok(
    $$
    INSERT INTO public.catalog_item_images (
        organization_id, item_id, file_extension
    )
    VALUES (
        current_setting('test.capacity_org')::uuid,
        current_setting('test.capacity_item')::uuid,
        'png'
    )
    $$,
    'P0001',
    'Catalog storage limit reached',
    'Authenticated owner cannot exceed storage capacity'
);

RESET ROLE;

SELECT set_config(
    'test.storage_path',
    (
        SELECT object_path
        FROM public.catalog_item_images
        WHERE organization_id =
            current_setting('test.capacity_org')::uuid
        LIMIT 1
    ),
    true
);

SELECT ok(
    private.can_upload_catalog_image(
        current_setting('test.storage_path')
    ),
    'Owner upload authorization succeeds at exact capacity'
);

SELECT ok(
    NOT private.can_upload_catalog_image(
        current_setting('test.storage_path') || '.invalid'
    ),
    'Unreserved upload path is rejected'
);

SELECT set_config(
    'request.jwt.claim.sub',
    current_setting('test.capacity_outsider'),
    true
);

SELECT set_config(
    'request.jwt.claims',
    jsonb_build_object(
        'sub', current_setting('test.capacity_outsider'),
        'role', 'authenticated'
    )::text,
    true
);

SELECT ok(
    NOT private.can_upload_catalog_image(
        current_setting('test.storage_path')
    ),
    'Outsider cannot upload to another organization'
);

SELECT set_config(
    'request.jwt.claim.sub', '', true
);

SELECT set_config(
    'request.jwt.claims', '{}', true
);

SELECT ok(
    NOT private.can_upload_catalog_image(
        current_setting('test.storage_path')
    ),
    'Unauthenticated upload is rejected'
);

SELECT is(
    private.get_catalog_storage_bytes_used(
        current_setting('test.capacity_org')::uuid
    ),
    5242880::bigint,
    'Authorization attempts do not increase usage'
);

DELETE FROM public.catalog_item_images
WHERE organization_id =
    current_setting('test.capacity_org')::uuid;

SELECT is(
    private.get_catalog_storage_bytes_used(
        current_setting('test.capacity_org')::uuid
    ),
    0::bigint,
    'Reservation cleanup restores available capacity'
);

SELECT * FROM finish();

ROLLBACK;