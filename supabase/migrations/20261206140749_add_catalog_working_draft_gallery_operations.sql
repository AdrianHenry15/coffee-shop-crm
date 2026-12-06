-- Shared authorization, locking, and revision check.
-- Only the guarded RPCs below can call this helper.
CREATE FUNCTION private.lock_catalog_working_draft(
  p_organization_id uuid,
  p_item_id uuid,
  p_expected_revision bigint
)
RETURNS public.catalog_item_working_drafts
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_status text;
  v_draft public.catalog_item_working_drafts%ROWTYPE;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  IF NOT coalesce(
    private.can_manage_catalog(p_organization_id),
    false
  ) THEN
    RAISE EXCEPTION 'Catalog management access required'
      USING ERRCODE = '42501';
  END IF;

  IF p_item_id IS NULL
    OR p_expected_revision IS NULL
    OR p_expected_revision < 1
  THEN
    RAISE EXCEPTION 'Item and draft revision are required'
      USING ERRCODE = '22023';
  END IF;

  PERFORM 1
  FROM public.organizations
  WHERE id = p_organization_id
  FOR UPDATE;

  SELECT status INTO v_status
  FROM public.catalog_items
  WHERE id = p_item_id
    AND organization_id = p_organization_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Catalog item not found or access denied'
      USING ERRCODE = '42501';
  END IF;

  IF v_status <> 'published' THEN
    RAISE EXCEPTION 'The live product status changed; reload the editor'
      USING ERRCODE = '40001';
  END IF;

  SELECT * INTO v_draft
  FROM public.catalog_item_working_drafts
  WHERE item_id = p_item_id
    AND organization_id = p_organization_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Working draft not found; reopen the editor'
      USING ERRCODE = '22023';
  END IF;

  IF v_draft.revision <> p_expected_revision THEN
    RAISE EXCEPTION 'This draft changed; reload before saving'
      USING ERRCODE = '40001';
  END IF;

  RETURN v_draft;
END;
$$;

REVOKE ALL ON FUNCTION
  private.lock_catalog_working_draft(uuid, uuid, bigint)
FROM PUBLIC, anon, authenticated, service_role;

-- Reserve a new file without adding it to either saved gallery.
CREATE FUNCTION public.reserve_catalog_working_draft_image(
  p_organization_id uuid,
  p_item_id uuid,
  p_expected_revision bigint,
  p_file_extension text
)
RETURNS TABLE (
  id uuid,
  object_path text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_draft public.catalog_item_working_drafts%ROWTYPE;
  v_position integer;
BEGIN
  v_draft := private.lock_catalog_working_draft(
    p_organization_id,
    p_item_id,
    p_expected_revision
  );

  IF p_file_extension IS NULL
    OR p_file_extension NOT IN ('jpg', 'png', 'webp')
  THEN
    RAISE EXCEPTION 'Choose a JPEG, PNG, or WebP image'
      USING ERRCODE = '22023';
  END IF;

  SELECT coalesce(max(image.position), -1) + 1
  INTO v_position
  FROM public.catalog_item_images AS image
  WHERE image.organization_id = p_organization_id
    AND image.item_id = p_item_id
    AND image.working_draft_id = v_draft.id;

  RETURN QUERY
  INSERT INTO public.catalog_item_images AS image (
    organization_id,
    item_id,
    working_draft_id,
    file_extension,
    alt_text,
    position
  )
  VALUES (
    p_organization_id,
    p_item_id,
    v_draft.id,
    p_file_extension,
    '',
    v_position
  )
  RETURNING image.id, image.object_path;
END;
$$;

REVOKE ALL ON FUNCTION
  public.reserve_catalog_working_draft_image(
    uuid, uuid, bigint, text
  )
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
  public.reserve_catalog_working_draft_image(
    uuid, uuid, bigint, text
  )
TO authenticated;

-- Save gallery order, inclusion, and alternative text privately.
-- Input format: [{ "id": "...", "alt_text": "..." }]
-- File paths are resolved from scoped database records.
CREATE FUNCTION public.save_catalog_working_draft_gallery(
  p_organization_id uuid,
  p_item_id uuid,
  p_expected_revision bigint,
  p_images jsonb
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_draft public.catalog_item_working_drafts%ROWTYPE;
  v_image public.catalog_item_images%ROWTYPE;
  v_entry record;
  v_images jsonb := '[]'::jsonb;
  v_next_revision bigint;
BEGIN
  v_draft := private.lock_catalog_working_draft(
    p_organization_id,
    p_item_id,
    p_expected_revision
  );

  IF p_images IS NULL
    OR jsonb_typeof(p_images) IS DISTINCT FROM 'array'
    OR octet_length(p_images::text) > 65536
  THEN
    RAISE EXCEPTION 'Invalid draft gallery'
      USING ERRCODE = '22023';
  END IF;

  IF NOT extensions.jsonb_matches_schema(
    '{
      "type": "array",
      "maxItems": 20,
      "items": {
        "type": "object",
        "additionalProperties": false,
        "required": ["id", "alt_text"],
        "properties": {
          "id": {
            "type": "string",
            "pattern": "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
          },
          "alt_text": {
            "type": "string",
            "maxLength": 500
          }
        }
      }
    }'::json,
    p_images
  ) THEN
    RAISE EXCEPTION 'Use up to 20 images with valid descriptions'
      USING ERRCODE = '22023';
  END IF;

  IF (
    SELECT count(*)
    FROM jsonb_array_elements(p_images)
  ) <> (
    SELECT count(DISTINCT (entry ->> 'id')::uuid)
    FROM jsonb_array_elements(p_images) AS entry
  ) THEN
    RAISE EXCEPTION 'Gallery images must be unique'
      USING ERRCODE = '22023';
  END IF;

  FOR v_entry IN
    SELECT value, ordinality
    FROM jsonb_array_elements(p_images) WITH ORDINALITY
  LOOP
    SELECT * INTO v_image
    FROM public.catalog_item_images AS image
    WHERE image.id = (v_entry.value ->> 'id')::uuid
      AND image.organization_id = p_organization_id
      AND image.item_id = p_item_id
      AND (
        image.working_draft_id IS NULL
        OR image.working_draft_id = v_draft.id
      )
    FOR SHARE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Gallery image not found or access denied'
        USING ERRCODE = '42501';
    END IF;

    v_images := v_images || jsonb_build_array(
      (
        to_jsonb(v_image)
          - 'created_at'
          - 'updated_at'
          - 'working_draft_id'
      ) || jsonb_build_object(
        'alt_text', btrim(v_entry.value ->> 'alt_text'),
        'position', v_entry.ordinality - 1
      )
    );
  END LOOP;

  UPDATE public.catalog_item_working_drafts
  SET
    images = v_images,
    revision = revision + 1,
    updated_at = clock_timestamp()
  WHERE id = v_draft.id
    AND organization_id = p_organization_id
  RETURNING revision INTO v_next_revision;

  RETURN v_next_revision;
END;
$$;

REVOKE ALL ON FUNCTION
  public.save_catalog_working_draft_gallery(
    uuid, uuid, bigint, jsonb
  )
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
  public.save_catalog_working_draft_gallery(
    uuid, uuid, bigint, jsonb
  )
TO authenticated;

-- Release an unused staged upload.
-- Saved gallery references must be removed first.
-- Stored files enter the existing cleanup queue.
CREATE FUNCTION public.release_catalog_working_draft_image(
  p_organization_id uuid,
  p_item_id uuid,
  p_expected_revision bigint,
  p_image_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_draft public.catalog_item_working_drafts%ROWTYPE;
  v_deleted_id uuid;
BEGIN
  v_draft := private.lock_catalog_working_draft(
    p_organization_id,
    p_item_id,
    p_expected_revision
  );

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements(v_draft.images) AS image
    WHERE (image ->> 'id')::uuid = p_image_id
  ) THEN
    RAISE EXCEPTION 'Remove the image from the saved draft gallery first'
      USING ERRCODE = '22023';
  END IF;

  DELETE FROM public.catalog_item_images
  WHERE id = p_image_id
    AND organization_id = p_organization_id
    AND item_id = p_item_id
    AND working_draft_id = v_draft.id
  RETURNING id INTO v_deleted_id;

  IF v_deleted_id IS NULL THEN
    RAISE EXCEPTION 'Staged image not found or access denied'
      USING ERRCODE = '42501';
  END IF;

  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION
  public.release_catalog_working_draft_image(
    uuid, uuid, bigint, uuid
  )
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
  public.release_catalog_working_draft_image(
    uuid, uuid, bigint, uuid
  )
TO authenticated;