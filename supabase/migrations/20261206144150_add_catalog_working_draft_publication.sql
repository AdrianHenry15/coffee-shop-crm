-- Save the complete editor in one transaction.
-- If either save fails, neither change is committed.
CREATE FUNCTION public.save_complete_catalog_working_draft(
  p_organization_id uuid,
  p_item_id uuid,
  p_expected_revision bigint,
  p_item_data jsonb,
  p_sections jsonb,
  p_images jsonb
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_revision bigint;
BEGIN
  v_revision := public.save_catalog_item_working_draft(
    p_organization_id,
    p_item_id,
    p_expected_revision,
    p_item_data,
    p_sections
  );

  RETURN public.save_catalog_working_draft_gallery(
    p_organization_id,
    p_item_id,
    v_revision,
    p_images
  );
END;
$$;

REVOKE ALL ON FUNCTION
  public.save_complete_catalog_working_draft(
    uuid, uuid, bigint, jsonb, jsonb, jsonb
  )
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
  public.save_complete_catalog_working_draft(
    uuid, uuid, bigint, jsonb, jsonb, jsonb
  )
TO authenticated;

-- Keep staged files protected while their reservations exist.
-- Release/discard removes the reservation before file cleanup.
ALTER POLICY "Catalog managers can delete catalog image files"
ON storage.objects
USING (
  bucket_id = 'catalog-images'
  AND EXISTS (
    SELECT 1
    FROM public.catalog_items AS item
    WHERE item.organization_id::text =
      split_part(storage.objects.name, '/', 1)
      AND item.id::text =
        split_part(storage.objects.name, '/', 2)
      AND private.can_manage_catalog(item.organization_id)
  )
  AND NOT EXISTS (
    SELECT 1
    FROM public.catalog_item_images AS image
    JOIN public.catalog_items AS item
      ON item.id = image.item_id
      AND item.organization_id = image.organization_id
    WHERE image.object_path = storage.objects.name
      AND (
        image.working_draft_id IS NOT NULL
        OR item.status = 'published'
      )
  )
);

CREATE FUNCTION public.publish_catalog_item_working_draft(
  p_organization_id uuid,
  p_item_id uuid,
  p_expected_revision bigint
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_draft public.catalog_item_working_drafts%ROWTYPE;
  v_live public.catalog_items%ROWTYPE;
  v_image public.catalog_item_images%ROWTYPE;
  v_entry record;
BEGIN
  v_draft := private.lock_catalog_working_draft(
    p_organization_id,
    p_item_id,
    p_expected_revision
  );

  -- Detect changes to live details, sections, or image metadata.
  IF private.catalog_item_edit_snapshot(
    p_organization_id,
    p_item_id
  ) IS DISTINCT FROM v_draft.base_snapshot THEN
    RAISE EXCEPTION
      'The live product changed after this draft started; reload before publishing'
      USING ERRCODE = '40001';
  END IF;

  SELECT * INTO STRICT v_live
  FROM public.catalog_items
  WHERE id = p_item_id
    AND organization_id = p_organization_id;

  IF (v_draft.item_data ->> 'template_version_id')::uuid
    IS DISTINCT FROM v_live.template_version_id
  THEN
    RAISE EXCEPTION 'The product template cannot change here'
      USING ERRCODE = '22023';
  END IF;

  IF v_draft.item_data ->> 'slug'
    IS DISTINCT FROM v_live.slug
  THEN
    RAISE EXCEPTION 'The published product URL cannot change here'
      USING ERRCODE = '22023';
  END IF;

  IF (
    SELECT count(*)
    FROM jsonb_array_elements(v_draft.images)
  ) <> (
    SELECT count(DISTINCT (image ->> 'id')::uuid)
    FROM jsonb_array_elements(v_draft.images) AS image
  ) THEN
    RAISE EXCEPTION 'Gallery images must be unique'
      USING ERRCODE = '22023';
  END IF;

  -- Every selected image must belong to this item and be uploaded.
  FOR v_entry IN
    SELECT value
    FROM jsonb_array_elements(v_draft.images)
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
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Gallery image not found or access denied'
        USING ERRCODE = '42501';
    END IF;

    IF NOT EXISTS (
      SELECT 1
      FROM storage.objects AS object
      WHERE object.bucket_id = 'catalog-images'
        AND object.name = v_image.object_path
    ) THEN
      RAISE EXCEPTION
        'A selected image has not finished uploading; retry or remove it'
        USING ERRCODE = '23514';
    END IF;
  END LOOP;

  -- Existing item guards enforce template field types,
  -- required fields, pricing, and template availability.
  UPDATE public.catalog_items
  SET
    name = v_draft.item_data ->> 'name',
    summary = v_draft.item_data ->> 'summary',
    attributes = v_draft.item_data -> 'attributes',
    price_mode = v_draft.item_data ->> 'price_mode',
    price_cents = (v_draft.item_data ->> 'price_cents')::bigint,
    currency = v_draft.item_data ->> 'currency'
  WHERE id = p_item_id
    AND organization_id = p_organization_id
    AND status = 'published';

  -- Replace sections inside this same transaction.
  DELETE FROM public.catalog_item_sections
  WHERE item_id = p_item_id
    AND organization_id = p_organization_id;

  FOR v_entry IN
    SELECT value, ordinality
    FROM jsonb_array_elements(v_draft.sections) WITH ORDINALITY
  LOOP
    INSERT INTO public.catalog_item_sections (
      id,
      organization_id,
      item_id,
      title,
      kind,
      position,
      content
    )
    VALUES (
      (v_entry.value ->> 'id')::uuid,
      p_organization_id,
      p_item_id,
      v_entry.value ->> 'title',
      v_entry.value ->> 'kind',
      (v_entry.ordinality - 1)::integer,
      v_entry.value -> 'content'
    );
  END LOOP;

  -- Removed live files enter the existing delayed cleanup queue.
  DELETE FROM public.catalog_item_images AS image
  WHERE image.organization_id = p_organization_id
    AND image.item_id = p_item_id
    AND image.working_draft_id IS NULL
    AND NOT EXISTS (
      SELECT 1
      FROM jsonb_array_elements(v_draft.images) AS selected(value)
      WHERE (selected.value ->> 'id')::uuid = image.id
    );

  -- Apply draft order/descriptions and promote selected uploads.
  FOR v_entry IN
    SELECT value, ordinality
    FROM jsonb_array_elements(v_draft.images) WITH ORDINALITY
  LOOP
    UPDATE public.catalog_item_images
    SET
      working_draft_id = NULL,
      alt_text = v_entry.value ->> 'alt_text',
      position = (v_entry.ordinality - 1)::integer
    WHERE id = (v_entry.value ->> 'id')::uuid
      AND organization_id = p_organization_id
      AND item_id = p_item_id
      AND (
        working_draft_id IS NULL
        OR working_draft_id = v_draft.id
      );
  END LOOP;

  -- Selected uploads are now ordinary images.
  -- Any remaining unused staged reservations cascade-delete
  -- and enter cleanup if their files exist.
  DELETE FROM public.catalog_item_working_drafts
  WHERE id = v_draft.id
    AND organization_id = p_organization_id;

  RETURN p_item_id;
END;
$$;

REVOKE ALL ON FUNCTION
  public.publish_catalog_item_working_draft(
    uuid, uuid, bigint
  )
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
  public.publish_catalog_item_working_draft(
    uuid, uuid, bigint
  )
TO authenticated;