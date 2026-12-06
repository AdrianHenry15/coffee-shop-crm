BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(78);

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_member uuid := gen_random_uuid();
  v_outsider uuid := gen_random_uuid();
  v_org uuid := gen_random_uuid();
  v_other_org uuid := gen_random_uuid();
  v_template uuid;
  v_version uuid;
  v_item uuid;
  v_unpublished uuid;
  v_image_path text;
BEGIN
  INSERT INTO auth.users (
    id,
    instance_id,
    aud,
    role,
    email,
    encrypted_password,
    email_confirmed_at
  )
  SELECT
    actor.id,
    '00000000-0000-0000-0000-000000000000',
    'authenticated',
    'authenticated',
    'working-draft-' || actor.id::text || '@test.local',
    '',
    now()
  FROM unnest(
    ARRAY[v_owner, v_member, v_outsider]
  ) AS actor(id);

  INSERT INTO private.account_legal_acceptances (
    user_id,
    terms_version,
    privacy_version,
    source
  )
  SELECT
    actor.id,
    '2026-11-03',
    '2026-11-03',
    'authenticated_acceptance'
  FROM unnest(
    ARRAY[v_owner, v_member, v_outsider]
  ) AS actor(id);

  INSERT INTO public.organizations (id, name, slug)
  VALUES
    (v_org, 'Working Draft Test', 'working-draft-' || v_org),
    (
      v_other_org,
      'Other Workspace',
      'working-draft-other-' || v_other_org
    );

  UPDATE public.organization_subscriptions
  SET plan_id = 'starter', status = 'active'
  WHERE organization_id IN (v_org, v_other_org);

  INSERT INTO public.organization_members (
    organization_id,
    user_id,
    role,
    status
  )
  VALUES
    (v_org, v_owner, 'owner', 'active'),
    (v_org, v_member, 'member', 'active'),
    (v_other_org, v_outsider, 'owner', 'active');

  PERFORM set_config(
    'request.jwt.claim.sub',
    v_owner::text,
    true
  );

  v_template := public.create_catalog_template(
    v_org,
    'Working Draft Equipment',
    '',
    'product',
    '[
      {
        "key": "model",
        "label": "Model",
        "type": "text",
        "required": true
      }
    ]'::jsonb
  );

  SELECT id INTO STRICT v_version
  FROM public.catalog_template_versions
  WHERE template_id = v_template
    AND organization_id = v_org
    AND status = 'active';

  INSERT INTO public.catalog_items (
    organization_id,
    template_version_id,
    name,
    slug,
    attributes
  )
  VALUES (
    v_org,
    v_version,
    'Live Equipment',
    'live-equipment',
    '{"model":"Live model"}'::jsonb
  )
  RETURNING id INTO v_item;

  INSERT INTO public.catalog_item_sections (
    organization_id,
    item_id,
    kind,
    title,
    position,
    content
  )
  VALUES (
    v_org,
    v_item,
    'text',
    'Description',
    0,
    '{"text":"Live description"}'::jsonb
  );

  -- Metadata reservation only; no Storage file is created.
  INSERT INTO public.catalog_item_images (
    organization_id,
    item_id,
    file_extension,
    alt_text,
    position
  )
  VALUES (
    v_org,
    v_item,
    'webp',
    'Live equipment photo',
    0
  )
  RETURNING object_path INTO v_image_path;

  UPDATE public.catalog_items
  SET status = 'published'
  WHERE id = v_item;

  INSERT INTO public.catalog_items (
    organization_id,
    template_version_id,
    name,
    slug,
    attributes
  )
  VALUES (
    v_org,
    v_version,
    'Unpublished Equipment',
    'unpublished-equipment',
    '{"model":"Draft model"}'::jsonb
  )
  RETURNING id INTO v_unpublished;

  PERFORM set_config('test.wd_owner', v_owner::text, true);
  PERFORM set_config('test.wd_member', v_member::text, true);
  PERFORM set_config('test.wd_outsider', v_outsider::text, true);
  PERFORM set_config('test.wd_org', v_org::text, true);
  PERFORM set_config('test.wd_item', v_item::text, true);
  PERFORM set_config(
    'test.wd_unpublished',
    v_unpublished::text,
    true
  );
  PERFORM set_config('test.wd_image_path', v_image_path, true);
  PERFORM set_config(
    'test.wd_snapshot',
    private.catalog_item_edit_snapshot(v_org, v_item)::text,
    true
  );
END;
$$;

-- 1–2: Execution permissions.
SELECT ok(
  NOT has_function_privilege(
    'anon',
    'public.begin_catalog_item_working_draft(uuid,uuid)',
    'EXECUTE'
  ),
  'Anonymous callers cannot start working drafts'
);

SELECT ok(
  has_function_privilege(
    'authenticated',
    'public.begin_catalog_item_working_draft(uuid,uuid)',
    'EXECUTE'
  ),
  'Authenticated callers can invoke the guarded function'
);

SET LOCAL ROLE authenticated;

-- 3: Missing identity.
SELECT set_config('request.jwt.claim.sub', '', true);

SELECT throws_ok(
  $$
    SELECT public.begin_catalog_item_working_draft(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid
    );
  $$,
  '42501',
  'Authentication required',
  'An authenticated identity is required'
);

-- 4: Ordinary workspace member.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_member'),
  true
);

SELECT throws_ok(
  $$
    SELECT public.begin_catalog_item_working_draft(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid
    );
  $$,
  '42501',
  'Catalog management access required',
  'Ordinary members cannot start working drafts'
);

-- 5: Owner of another workspace.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_outsider'),
  true
);

SELECT throws_ok(
  $$
    SELECT public.begin_catalog_item_working_draft(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid
    );
  $$,
  '42501',
  'Catalog management access required',
  'Other workspace owners cannot edit this product'
);

-- 6: Authorized owner starts a working draft.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_owner'),
  true
);

SELECT lives_ok(
  $$
    SELECT set_config(
      'test.wd_draft',
      public.begin_catalog_item_working_draft(
        current_setting('test.wd_org')::uuid,
        current_setting('test.wd_item')::uuid
      )::text,
      true
    );
  $$,
  'Owner can start a working draft'
);

-- 7–10: Live content remains intact and draft copies exist.
SELECT is(
  (
    SELECT status
    FROM public.catalog_items
    WHERE id = current_setting('test.wd_item')::uuid
  ),
  'published',
  'Starting a draft keeps the live product published'
);

SELECT is(
  (
    SELECT attributes ->> 'model'
    FROM public.catalog_items
    WHERE id = current_setting('test.wd_item')::uuid
  ),
  'Live model',
  'Live specifications remain unchanged'
);

SELECT is(
  (
    SELECT jsonb_array_length(sections)
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_draft')::uuid
  ),
  1,
  'Working draft includes the live content section'
);

SELECT is(
  (
    SELECT jsonb_array_length(images)
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_draft')::uuid
  ),
  1,
  'Working draft references the existing image'
);

-- 11–12: Reopening resumes rather than duplicates.
SELECT is(
  public.begin_catalog_item_working_draft(
    current_setting('test.wd_org')::uuid,
    current_setting('test.wd_item')::uuid
  ),
  current_setting('test.wd_draft')::uuid,
  'Reopening returns the existing working draft'
);

SELECT is(
  (
    SELECT count(*)
    FROM public.catalog_item_working_drafts
    WHERE item_id = current_setting('test.wd_item')::uuid
  ),
  1::bigint,
  'Only one working draft exists for the product'
);

-- 13–14: Direct writes cannot bypass future guarded save/publish RPCs.
SELECT throws_ok(
  $$
    UPDATE public.catalog_item_working_drafts
    SET item_data = '{}'::jsonb
    WHERE id = current_setting('test.wd_draft')::uuid;
  $$,
  '42501',
  NULL::text,
  'Direct working-draft updates are blocked'
);

SELECT throws_ok(
  $$
    DELETE FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_draft')::uuid;
  $$,
  '42501',
  NULL::text,
  'Direct working-draft deletion is blocked'
);

-- 15–16: Draft content is restricted to catalog managers.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_member'),
  true
);

SELECT is(
  (SELECT count(*) FROM public.catalog_item_working_drafts),
  0::bigint,
  'Ordinary members cannot read working drafts'
);

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_outsider'),
  true
);

SELECT is(
  (SELECT count(*) FROM public.catalog_item_working_drafts),
  0::bigint,
  'Other workspaces cannot read working drafts'
);

-- 17: Existing unpublished products retain their normal draft workflow.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_owner'),
  true
);

SELECT throws_ok(
  $$
    SELECT public.begin_catalog_item_working_draft(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_unpublished')::uuid
    );
  $$,
  '22023',
  'Working drafts require a published catalog item',
  'Unpublished products do not get a second draft'
);

-- 18–20: Preserve the base version and reuse the image file path.
SELECT is(
  (
    SELECT base_snapshot
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_draft')::uuid
  ),
  current_setting('test.wd_snapshot')::jsonb,
  'Base snapshot matches the original live content'
);

SELECT is(
  (
    SELECT revision
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_draft')::uuid
  ),
  1::bigint,
  'A new working draft starts at revision one'
);

SELECT is(
  (
    SELECT images -> 0 ->> 'object_path'
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_draft')::uuid
  ),
  current_setting('test.wd_image_path'),
  'Existing image paths are reused without copying files'
);

-- Helper used only by these tests.
RESET ROLE;

CREATE FUNCTION pg_temp.save_working_fixture(
  p_revision bigint DEFAULT NULL,
  p_summary text DEFAULT 'Private summary',
  p_slug text DEFAULT NULL,
  p_sections jsonb DEFAULT NULL,
  p_attributes jsonb DEFAULT NULL
)
RETURNS bigint
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT public.save_catalog_item_working_draft(
    d.organization_id,
    d.item_id,
    coalesce(p_revision, d.revision),
    jsonb_set(
      jsonb_set(
        jsonb_set(
          d.item_data,
          '{summary}',
          to_jsonb(p_summary)
        ),
        '{slug}',
        to_jsonb(coalesce(p_slug, d.item_data ->> 'slug'))
      ),
      '{attributes}',
      coalesce(p_attributes, d.item_data -> 'attributes')
    ),
    coalesce(
      p_sections,
      (
        SELECT coalesce(
          jsonb_agg(
            jsonb_build_object(
              'id', section.value -> 'id',
              'title', section.value -> 'title',
              'kind', section.value -> 'kind',
              'content', section.value -> 'content'
            )
            ORDER BY section.position
          ),
          '[]'::jsonb
        )
        FROM jsonb_array_elements(d.sections)
          WITH ORDINALITY AS section(value, position)
      )
    )
  )
  FROM public.catalog_item_working_drafts AS d
  WHERE d.id = current_setting('test.wd_draft')::uuid;
$$;

SET LOCAL ROLE authenticated;

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_owner'),
  true
);

-- 21: Save changed details and sections together.
SELECT lives_ok(
  $$
    SELECT pg_temp.save_working_fixture(
      p_revision => 1,
      p_attributes => '{"model":"Private model"}'::jsonb,
      p_sections => jsonb_build_array(
        jsonb_build_object(
          'id', (
            SELECT sections -> 0 ->> 'id'
            FROM public.catalog_item_working_drafts
            WHERE id = current_setting('test.wd_draft')::uuid
          ),
          'title', 'Description',
          'kind', 'text',
          'content', jsonb_build_object(
            'text', 'Private description'
          )
        )
      )
    );
  $$,
  'Owner can save private details and content together'
);

-- 22: Compare every live field, section, and image with the original.
RESET ROLE;

SELECT is(
  private.catalog_item_edit_snapshot(
    current_setting('test.wd_org')::uuid,
    current_setting('test.wd_item')::uuid
  ),
  current_setting('test.wd_snapshot')::jsonb,
  'Saving a working draft leaves all live content unchanged'
);

SET LOCAL ROLE authenticated;

-- 23–26: Changes exist only in the working draft.
SELECT is(
  (
    SELECT item_data ->> 'summary'
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_draft')::uuid
  ),
  'Private summary',
  'Changed summary is stored privately'
);

SELECT is(
  (
    SELECT item_data -> 'attributes' ->> 'model'
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_draft')::uuid
  ),
  'Private model',
  'Changed specifications are stored privately'
);

SELECT is(
  (
    SELECT sections -> 0 -> 'content' ->> 'text'
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_draft')::uuid
  ),
  'Private description',
  'Changed page content is stored privately'
);

SELECT is(
  (
    SELECT revision
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_draft')::uuid
  ),
  2::bigint,
  'Saving advances the draft revision'
);

-- 27–28: An older editor cannot overwrite the saved changes.
SELECT throws_ok(
  $$
    SELECT pg_temp.save_working_fixture(
      p_revision => 1,
      p_summary => 'Stale replacement'
    );
  $$,
  '40001',
  'This draft changed; reload before saving',
  'Stale editor saves are rejected'
);

SELECT is(
  (
    SELECT revision
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_draft')::uuid
  ),
  2::bigint,
  'Rejected saves do not advance the revision'
);

-- 29: Specification references must belong to the template.
SELECT throws_ok(
  $$
    SELECT pg_temp.save_working_fixture(
      p_sections => '[
        {
          "id": "00000000-0000-4000-8000-000000000099",
          "title": "Specifications",
          "kind": "specifications",
          "content": {
            "field_keys": ["unknown_field"]
          }
        }
      ]'::jsonb
    );
  $$,
  '22023',
  'A specification field is not in this template',
  'Unknown specification references are rejected'
);

-- 30: Editing preserves the published URL.
SELECT throws_ok(
  $$
    SELECT pg_temp.save_working_fixture(
      p_slug => 'changed-live-url'
    );
  $$,
  '22023',
  'The published product URL cannot change here',
  'Working drafts preserve existing product URLs'
);

-- 31: Ordinary members cannot save drafts.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_member'),
  true
);

SELECT throws_ok(
  $$
    SELECT public.save_catalog_item_working_draft(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      2,
      '{}'::jsonb,
      '[]'::jsonb
    );
  $$,
  '42501',
  'Catalog management access required',
  'Ordinary members cannot save working drafts'
);

-- 32: Owners of other workspaces cannot save drafts.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_outsider'),
  true
);

SELECT throws_ok(
  $$
    SELECT public.save_catalog_item_working_draft(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      2,
      '{}'::jsonb,
      '[]'::jsonb
    );
  $$,
  '42501',
  'Catalog management access required',
  'Other workspace owners cannot save working drafts'
);

-- 33–34: Save-function execution grants.
SELECT ok(
  NOT has_function_privilege(
    'anon',
    'public.save_catalog_item_working_draft(uuid,uuid,bigint,jsonb,jsonb)',
    'EXECUTE'
  ),
  'Anonymous callers cannot invoke draft saving'
);

SELECT ok(
  has_function_privilege(
    'authenticated',
    'public.save_catalog_item_working_draft(uuid,uuid,bigint,jsonb,jsonb)',
    'EXECUTE'
  ),
  'Authenticated callers can invoke guarded draft saving'
);

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_owner'),
  true
);

-- 35: Reserve an upload at the current draft revision.
SELECT lives_ok(
  $$
    SELECT set_config(
      'test.wd_staged_image',
      reservation.id::text,
      true
    )
    FROM public.reserve_catalog_working_draft_image(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      2,
      'webp'
    ) AS reservation;
  $$,
  'Owner can reserve a working-draft image'
);

-- 36: The upload belongs to this working draft.
SELECT is(
  (
    SELECT working_draft_id
    FROM public.catalog_item_images
    WHERE id = current_setting('test.wd_staged_image')::uuid
  ),
  current_setting('test.wd_draft')::uuid,
  'New upload is marked as staged'
);

-- 37: Reserving an upload does not change the live snapshot.
RESET ROLE;

SELECT is(
  private.catalog_item_edit_snapshot(
    current_setting('test.wd_org')::uuid,
    current_setting('test.wd_item')::uuid
  ),
  current_setting('test.wd_snapshot')::jsonb,
  'Staged uploads are excluded from live content'
);

SET LOCAL ROLE authenticated;

-- 38–39: Ordinary members cannot see or reserve staged uploads.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_member'),
  true
);

SELECT is(
  (
    SELECT count(*)
    FROM public.catalog_item_images
    WHERE id = current_setting('test.wd_staged_image')::uuid
  ),
  0::bigint,
  'Ordinary members cannot read staged image records'
);

SELECT throws_ok(
  $$
    SELECT *
    FROM public.reserve_catalog_working_draft_image(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      2,
      'webp'
    );
  $$,
  '42501',
  'Catalog management access required',
  'Ordinary members cannot reserve draft uploads'
);

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_owner'),
  true
);

-- 40: A direct update cannot promote an upload.
SELECT throws_ok(
  $$
    UPDATE public.catalog_item_images
    SET working_draft_id = NULL
    WHERE id = current_setting('test.wd_staged_image')::uuid;
  $$,
  '23514',
  'Image publication requires the publishing workflow',
  'Direct promotion of staged images is blocked'
);

-- 41: Save a private gallery with the staged image first.
SELECT lives_ok(
  $$
    SELECT public.save_catalog_working_draft_gallery(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      2,
      jsonb_build_array(
        jsonb_build_object(
          'id', current_setting('test.wd_staged_image'),
          'alt_text', 'New draft photo'
        ),
        jsonb_build_object(
          'id', (
            SELECT images -> 0 ->> 'id'
            FROM public.catalog_item_working_drafts
            WHERE id = current_setting('test.wd_draft')::uuid
          ),
          'alt_text', 'Private original photo'
        )
      )
    );
  $$,
  'Owner can save private gallery order and descriptions'
);

-- 42–43: Existing live image metadata remains unchanged.
SELECT is(
  (
    SELECT alt_text
    FROM public.catalog_item_images
    WHERE item_id = current_setting('test.wd_item')::uuid
      AND working_draft_id IS NULL
  ),
  'Live equipment photo',
  'Draft descriptions do not change live image descriptions'
);

SELECT is(
  (
    SELECT count(*)
    FROM public.catalog_item_images
    WHERE item_id = current_setting('test.wd_item')::uuid
      AND working_draft_id IS NULL
  ),
  1::bigint,
  'Saving the draft gallery does not publish its upload'
);

-- 44: The draft primary image is independent of the live primary.
SELECT is(
  (
    SELECT images -> 0 ->> 'id'
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_draft')::uuid
  ),
  current_setting('test.wd_staged_image'),
  'The staged image can be primary in the draft'
);

-- 45: Gallery saves participate in revision checks.
SELECT throws_ok(
  $$
    SELECT public.save_catalog_working_draft_gallery(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      2,
      '[]'::jsonb
    );
  $$,
  '40001',
  'This draft changed; reload before saving',
  'Stale gallery saves are rejected'
);

-- 46: Referenced staged files cannot be released.
SELECT throws_ok(
  $$
    SELECT public.release_catalog_working_draft_image(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      3,
      current_setting('test.wd_staged_image')::uuid
    );
  $$,
  '22023',
  'Remove the image from the saved draft gallery first',
  'An image in the saved draft cannot be released'
);

-- 47–48: Removing images from a draft does not remove live images.
SELECT lives_ok(
  $$
    SELECT public.save_catalog_working_draft_gallery(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      3,
      '[]'::jsonb
    );
  $$,
  'Owner can save an empty draft gallery'
);

SELECT is(
  (
    SELECT count(*)
    FROM public.catalog_item_images
    WHERE item_id = current_setting('test.wd_item')::uuid
      AND working_draft_id IS NULL
  ),
  1::bigint,
  'Removing draft images preserves the live gallery'
);

-- 49–50: Release an unused upload reservation.
SELECT lives_ok(
  $$
    SELECT public.release_catalog_working_draft_image(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      4,
      current_setting('test.wd_staged_image')::uuid
    );
  $$,
  'Owner can release an unused staged upload'
);

SELECT is(
  (
    SELECT count(*)
    FROM public.catalog_item_images
    WHERE id = current_setting('test.wd_staged_image')::uuid
  ),
  0::bigint,
  'Unused staged reservation is removed'
);

-- 51: Clients cannot supply arbitrary file paths.
SELECT throws_ok(
  $$
    SELECT public.save_catalog_working_draft_gallery(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      4,
      jsonb_build_array(
        jsonb_build_object(
          'id', '00000000-0000-4000-8000-000000000099',
          'alt_text', '',
          'object_path', 'another-workspace/private.webp'
        )
      )
    );
  $$,
  '22023',
  'Use up to 20 images with valid descriptions',
  'Client-supplied image paths are rejected'
);

-- 52: A gallery cannot contain the same image twice.
SELECT throws_ok(
  $$
    SELECT public.save_catalog_working_draft_gallery(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      4,
      '[
        {
          "id": "00000000-0000-4000-8000-000000000099",
          "alt_text": ""
        },
        {
          "id": "00000000-0000-4000-8000-000000000099",
          "alt_text": ""
        }
      ]'::jsonb
    );
  $$,
  '22023',
  'Gallery images must be unique',
  'Duplicate gallery references are rejected'
);

-- 53: Unknown or inaccessible image IDs cannot be attached.
SELECT throws_ok(
  $$
    SELECT public.save_catalog_working_draft_gallery(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      4,
      '[
        {
          "id": "00000000-0000-4000-8000-000000000099",
          "alt_text": ""
        }
      ]'::jsonb
    );
  $$,
  '42501',
  'Gallery image not found or access denied',
  'Unknown image references are rejected'
);

-- 54: Failed operations leave the saved revision unchanged.
SELECT is(
  (
    SELECT revision
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_draft')::uuid
  ),
  4::bigint,
  'Rejected gallery operations leave the draft unchanged'
);

-- 55: Pending changes prevent taking the live product offline.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_owner'),
  true
);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$
    UPDATE public.catalog_items
    SET status = 'draft'
    WHERE id = current_setting('test.wd_item')::uuid
      AND organization_id = current_setting('test.wd_org')::uuid;
  $$,
  '23514',
  'Publish or discard the working draft before taking this product offline',
  'Taking a product offline requires resolving its working draft'
);

-- 56: The editor rejects an outdated revision.
SELECT throws_ok(
  $$
    SELECT public.catalog_working_draft_editor_action(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      current_setting('test.wd_draft')::uuid,
      3,
      'discard'
    );
  $$,
  '40001',
  'This draft changed; reopen the editor before continuing',
  'A stale editor cannot discard newer changes'
);

-- 57: Ordinary workspace members cannot discard drafts.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_member'),
  true
);

SELECT throws_ok(
  $$
    SELECT public.catalog_working_draft_editor_action(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      current_setting('test.wd_draft')::uuid,
      4,
      'discard'
    );
  $$,
  '42501',
  'Catalog management access required',
  'Ordinary members cannot discard working drafts'
);

-- 58: Users outside the workspace cannot discard drafts.
SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_outsider'),
  true
);

SELECT throws_ok(
  $$
    SELECT public.catalog_working_draft_editor_action(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      current_setting('test.wd_draft')::uuid,
      4,
      'discard'
    );
  $$,
  '42501',
  'Catalog management access required',
  'Another workspace owner cannot discard this draft'
);

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_owner'),
  true
);

-- 59: The editor dispatcher can reserve an image.
SELECT lives_ok(
  $$
    SELECT set_config(
      'test.wd_editor_image',
      public.catalog_working_draft_editor_action(
        current_setting('test.wd_org')::uuid,
        current_setting('test.wd_item')::uuid,
        current_setting('test.wd_draft')::uuid,
        4,
        'reserve_image',
        '{"file_extension":"webp"}'::jsonb
      ) ->> 'id',
      true
    );
  $$,
  'The editor can reserve a staged image'
);

-- 60: The same dispatcher can release an unused reservation.
SELECT is(
  public.catalog_working_draft_editor_action(
    current_setting('test.wd_org')::uuid,
    current_setting('test.wd_item')::uuid,
    current_setting('test.wd_draft')::uuid,
    4,
    'release_image',
    jsonb_build_object(
      'image_id',
      current_setting('test.wd_editor_image')
    )
  ),
  '{"released":true}'::jsonb,
  'The editor can release an unused staged reservation'
);

-- Capture the entire live product before discarding.
RESET ROLE;

SELECT set_config(
  'test.wd_before_discard',
  private.catalog_item_edit_snapshot(
    current_setting('test.wd_org')::uuid,
    current_setting('test.wd_item')::uuid
  )::text,
  true
);

SET LOCAL ROLE authenticated;

-- 61: Discard returns the original product identity.
SELECT is(
  public.catalog_working_draft_editor_action(
    current_setting('test.wd_org')::uuid,
    current_setting('test.wd_item')::uuid,
    current_setting('test.wd_draft')::uuid,
    4,
    'discard'
  ),
  jsonb_build_object(
    'item_id',
    current_setting('test.wd_item')::uuid
  ),
  'The owner can discard the working draft'
);

-- 62: The draft is actually removed.
SELECT is(
  (
    SELECT count(*)
    FROM public.catalog_item_working_drafts
    WHERE item_id = current_setting('test.wd_item')::uuid
      AND organization_id = current_setting('test.wd_org')::uuid
  ),
  0::bigint,
  'Discard removes the working draft'
);

-- 63: Live content and images remain unchanged.
RESET ROLE;

SELECT is(
  private.catalog_item_edit_snapshot(
    current_setting('test.wd_org')::uuid,
    current_setting('test.wd_item')::uuid
  ),
  current_setting('test.wd_before_discard')::jsonb,
  'Discard preserves the complete live product'
);

-- Create a replacement draft, whose revision starts again at 1.
SET LOCAL ROLE authenticated;

SELECT set_config(
  'test.wd_replacement_draft',
  public.begin_catalog_item_working_draft(
    current_setting('test.wd_org')::uuid,
    current_setting('test.wd_item')::uuid
  )::text,
  true
);

-- 64: An old tab cannot affect a replacement draft,
-- even when its expected revision matches the new draft.
SELECT throws_ok(
  $$
    SELECT public.catalog_working_draft_editor_action(
      current_setting('test.wd_org')::uuid,
      current_setting('test.wd_item')::uuid,
      current_setting('test.wd_draft')::uuid,
      1,
      'discard'
    );
  $$,
  '40001',
  'This draft changed; reopen the editor before continuing',
  'An old editor cannot discard a replacement draft'
);

RESET ROLE;

-- Publication tests use the replacement draft created after test 64.
CREATE FUNCTION pg_temp.editor_publication_action(
  p_action text,
  p_revision bigint,
  p_payload jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE sql
AS $$
  SELECT public.catalog_working_draft_editor_action(
    current_setting('test.wd_org')::uuid,
    current_setting('test.wd_item')::uuid,
    current_setting('test.wd_replacement_draft')::uuid,
    p_revision,
    p_action,
    p_payload
  );
$$;

SELECT set_config(
  'test.wd_before_publication',
  private.catalog_item_edit_snapshot(
    current_setting('test.wd_org')::uuid,
    current_setting('test.wd_item')::uuid
  )::text,
  true
);

SELECT set_config(
  'request.jwt.claim.sub',
  current_setting('test.wd_owner'),
  true
);

SET LOCAL ROLE authenticated;

-- Reserve a replacement image through the actual editor entry point.
SELECT set_config(
  'test.wd_publication_upload',
  pg_temp.editor_publication_action(
    'reserve_image',
    1,
    '{"file_extension":"webp"}'::jsonb
  )::text,
  true
);

-- Build a complete editor payload from the existing draft.
SELECT set_config(
  'test.wd_publication_payload',
  jsonb_build_object(
    'item_data',
    draft.item_data || jsonb_build_object(
      'name', 'Updated Equipment',
      'summary', 'Updated equipment summary',
      'attributes', jsonb_build_object('model', 'Updated model')
    ),
    'sections',
    jsonb_build_array(
      jsonb_build_object(
        'id', draft.sections -> 0 ->> 'id',
        'title', 'Description',
        'kind', 'text',
        'content', jsonb_build_object(
          'text', 'Updated equipment description'
        )
      )
    ),
    'images',
    jsonb_build_array(
      jsonb_build_object(
        'id',
        current_setting('test.wd_publication_upload')::jsonb ->> 'id',
        'alt_text', 'Updated equipment photo'
      )
    )
  )::text,
  true
)
FROM public.catalog_item_working_drafts AS draft
WHERE draft.id = current_setting('test.wd_replacement_draft')::uuid;

-- 65: A complete save advances both internal save revisions.
SELECT is(
  pg_temp.editor_publication_action(
    'save',
    1,
    current_setting('test.wd_publication_payload')::jsonb
  ),
  '{"revision":3}'::jsonb,
  'The editor saves details, sections, and gallery together'
);

-- 66: Saving does not change the live product.
RESET ROLE;

SELECT is(
  private.catalog_item_edit_snapshot(
    current_setting('test.wd_org')::uuid,
    current_setting('test.wd_item')::uuid
  ),
  current_setting('test.wd_before_publication')::jsonb,
  'Saving a complete draft leaves the live product unchanged'
);

SET LOCAL ROLE authenticated;

-- 67: Invalid gallery data rolls back the preceding detail save.
SELECT throws_ok(
  $$
    SELECT pg_temp.editor_publication_action(
      'save',
      3,
      jsonb_set(
        jsonb_set(
          current_setting('test.wd_publication_payload')::jsonb,
          '{item_data,summary}',
          '"This must roll back"'::jsonb
        ),
        '{images}',
        '[
          {
            "id": "00000000-0000-4000-8000-000000000099",
            "alt_text": ""
          }
        ]'::jsonb
      )
    );
  $$,
  '42501',
  'Gallery image not found or access denied',
  'A failed complete save rolls back its detail changes'
);

-- 68: Neither revision nor summary changed after the failed save.
SELECT ok(
  (
    SELECT revision = 3
      AND item_data ->> 'summary' = 'Updated equipment summary'
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_replacement_draft')::uuid
  ),
  'A rejected save preserves the previous draft and revision'
);

-- 69: A reservation alone is insufficient for publication.
SELECT throws_ok(
  $$ SELECT pg_temp.editor_publication_action('publish', 3); $$,
  '23514',
  'A selected image has not finished uploading; retry or remove it',
  'Publication rejects an image whose upload is missing'
);

-- Storage metadata fixtures only: no real files are uploaded.
RESET ROLE;

INSERT INTO storage.objects (bucket_id, name)
VALUES
  (
    'catalog-images',
    current_setting('test.wd_image_path')
  ),
  (
    'catalog-images',
    current_setting('test.wd_publication_upload')::jsonb
      ->> 'object_path'
  )
ON CONFLICT DO NOTHING;

-- Simulate a concurrent change to the live product.
UPDATE public.catalog_items
SET name = 'Concurrent live edit'
WHERE id = current_setting('test.wd_item')::uuid
  AND organization_id = current_setting('test.wd_org')::uuid;

SET LOCAL ROLE authenticated;

-- 70: Publishing must not overwrite concurrent live changes.
SELECT throws_ok(
  $$ SELECT pg_temp.editor_publication_action('publish', 3); $$,
  '40001',
  'The live product changed after this draft started; reload before publishing',
  'Publication rejects conflicting live changes'
);

RESET ROLE;

UPDATE public.catalog_items
SET name = 'Live Equipment'
WHERE id = current_setting('test.wd_item')::uuid
  AND organization_id = current_setting('test.wd_org')::uuid;

-- Force a failure after the live details update and section deletion.
CREATE FUNCTION pg_temp.fail_working_draft_publication()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.item_id = current_setting('test.wd_item')::uuid THEN
    RAISE EXCEPTION 'Forced publication rollback'
      USING ERRCODE = 'P0001';
  END IF;

  RETURN NEW;
END;
$$;

CREATE TRIGGER test_fail_working_draft_publication
BEFORE INSERT ON public.catalog_item_sections
FOR EACH ROW
EXECUTE FUNCTION pg_temp.fail_working_draft_publication();

SET LOCAL ROLE authenticated;

-- 71: A failure partway through publication is propagated.
SELECT throws_ok(
  $$ SELECT pg_temp.editor_publication_action('publish', 3); $$,
  'P0001',
  'Forced publication rollback',
  'Publication reports a failure during section replacement'
);

RESET ROLE;

-- 72: Earlier live updates and deletions were rolled back.
SELECT is(
  private.catalog_item_edit_snapshot(
    current_setting('test.wd_org')::uuid,
    current_setting('test.wd_item')::uuid
  ),
  current_setting('test.wd_before_publication')::jsonb,
  'Failed publication restores the complete live product'
);

-- 73: The working draft remains available for retry.
SELECT ok(
  (
    SELECT revision = 3
      AND item_data ->> 'summary' = 'Updated equipment summary'
    FROM public.catalog_item_working_drafts
    WHERE id = current_setting('test.wd_replacement_draft')::uuid
  ),
  'Failed publication preserves the saved working draft'
);

DROP TRIGGER test_fail_working_draft_publication
ON public.catalog_item_sections;

SET LOCAL ROLE authenticated;

-- 74: Successful publication returns the original product ID.
SELECT is(
  pg_temp.editor_publication_action('publish', 3),
  jsonb_build_object(
    'item_id', current_setting('test.wd_item')::uuid
  ),
  'Publication preserves the original product identity'
);

-- 75: Details and content are updated without changing the URL.
SELECT ok(
  (
    SELECT item.status = 'published'
      AND item.slug = 'live-equipment'
      AND item.name = 'Updated Equipment'
      AND item.summary = 'Updated equipment summary'
      AND item.attributes ->> 'model' = 'Updated model'
      AND (
        SELECT count(*) = 1
          AND bool_and(
            section.title = 'Description'
            AND section.kind = 'text'
            AND section.content ->> 'text'
              = 'Updated equipment description'
          )
        FROM public.catalog_item_sections AS section
        WHERE section.item_id = item.id
          AND section.organization_id = item.organization_id
      )
    FROM public.catalog_items AS item
    WHERE item.id = current_setting('test.wd_item')::uuid
      AND item.organization_id = current_setting('test.wd_org')::uuid
  ),
  'Published details and sections replace the live version at the same URL'
);

-- 76: The chosen upload becomes the ordinary live gallery image.
SELECT ok(
  (
    SELECT count(*) = 1
      AND bool_and(
        image.id = (
          current_setting('test.wd_publication_upload')::jsonb
            ->> 'id'
        )::uuid
        AND image.working_draft_id IS NULL
        AND image.alt_text = 'Updated equipment photo'
        AND image.position = 0
      )
    FROM public.catalog_item_images AS image
    WHERE image.item_id = current_setting('test.wd_item')::uuid
      AND image.organization_id = current_setting('test.wd_org')::uuid
  ),
  'Publication promotes the selected upload and replaces the live gallery'
);

-- 77: Successful publication consumes the working draft.
SELECT is(
  (
    SELECT count(*)
    FROM public.catalog_item_working_drafts
    WHERE item_id = current_setting('test.wd_item')::uuid
      AND organization_id = current_setting('test.wd_org')::uuid
  ),
  0::bigint,
  'Successful publication removes the working draft'
);

RESET ROLE;

-- 78: Old files remain available pending delayed cleanup.
SELECT ok(
  EXISTS (
    SELECT 1
    FROM storage.objects
    WHERE bucket_id = 'catalog-images'
      AND name = current_setting('test.wd_image_path')
  ),
  'Publication preserves the old stored file for delayed cleanup'
);

SELECT * FROM finish();

ROLLBACK;