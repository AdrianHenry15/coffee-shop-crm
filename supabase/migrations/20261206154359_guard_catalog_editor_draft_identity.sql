-- Prevent taking a product offline while it has pending edits.
CREATE FUNCTION private.guard_catalog_pending_draft_status()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF OLD.status = 'published'
    AND NEW.status IS DISTINCT FROM 'published'
    AND EXISTS (
      SELECT 1
      FROM public.catalog_item_working_drafts AS draft
      WHERE draft.item_id = OLD.id
        AND draft.organization_id = OLD.organization_id
    )
  THEN
    RAISE EXCEPTION
      'Publish or discard the working draft before taking this product offline'
      USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION
  private.guard_catalog_pending_draft_status()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER b_guard_catalog_pending_draft_status
BEFORE UPDATE OF status ON public.catalog_items
FOR EACH ROW
EXECUTE FUNCTION private.guard_catalog_pending_draft_status();

-- Editor entry point: bind every operation to a specific draft.
CREATE FUNCTION public.catalog_working_draft_editor_action(
  p_organization_id uuid,
  p_item_id uuid,
  p_draft_id uuid,
  p_expected_revision bigint,
  p_action text,
  p_payload jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_draft public.catalog_item_working_drafts%ROWTYPE;
  v_revision bigint;
  v_item_id uuid;
  v_result jsonb;
  v_released boolean;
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
    OR p_draft_id IS NULL
    OR p_expected_revision IS NULL
    OR p_expected_revision < 1
  THEN
    RAISE EXCEPTION 'Item, draft, and revision are required'
      USING ERRCODE = '22023';
  END IF;

  IF p_action IS NULL
    OR p_action NOT IN (
      'save',
      'publish',
      'reserve_image',
      'release_image',
      'discard'
    )
  THEN
    RAISE EXCEPTION 'Unsupported editor action'
      USING ERRCODE = '22023';
  END IF;

  IF p_payload IS NULL
    OR jsonb_typeof(p_payload) IS DISTINCT FROM 'object'
    OR octet_length(p_payload::text) > 1048576
  THEN
    RAISE EXCEPTION 'Invalid editor payload'
      USING ERRCODE = '22023';
  END IF;

  PERFORM 1
  FROM public.organizations
  WHERE id = p_organization_id
  FOR UPDATE;

  PERFORM 1
  FROM public.catalog_items
  WHERE id = p_item_id
    AND organization_id = p_organization_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Catalog item not found or access denied'
      USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_draft
  FROM public.catalog_item_working_drafts
  WHERE item_id = p_item_id
    AND organization_id = p_organization_id
  FOR UPDATE;

  IF NOT FOUND
    OR v_draft.id IS DISTINCT FROM p_draft_id
    OR v_draft.revision IS DISTINCT FROM p_expected_revision
  THEN
    RAISE EXCEPTION
      'This draft changed; reopen the editor before continuing'
      USING ERRCODE = '40001';
  END IF;

  CASE p_action
    WHEN 'save' THEN
      v_revision := public.save_complete_catalog_working_draft(
        p_organization_id,
        p_item_id,
        p_expected_revision,
        p_payload -> 'item_data',
        p_payload -> 'sections',
        p_payload -> 'images'
      );

      RETURN jsonb_build_object('revision', v_revision);

    WHEN 'publish' THEN
      v_item_id := public.publish_catalog_item_working_draft(
        p_organization_id,
        p_item_id,
        p_expected_revision
      );

      RETURN jsonb_build_object('item_id', v_item_id);

    WHEN 'reserve_image' THEN
      SELECT to_jsonb(reservation)
      INTO v_result
      FROM public.reserve_catalog_working_draft_image(
        p_organization_id,
        p_item_id,
        p_expected_revision,
        p_payload ->> 'file_extension'
      ) AS reservation;

      RETURN v_result;

    WHEN 'release_image' THEN
      v_released := public.release_catalog_working_draft_image(
        p_organization_id,
        p_item_id,
        p_expected_revision,
        (p_payload ->> 'image_id')::uuid
      );

      RETURN jsonb_build_object('released', v_released);

    WHEN 'discard' THEN
      -- Existing live images have no working_draft_id.
      -- Only staged reservations cascade-delete.
      -- Their stored files use the existing cleanup queue.
      DELETE FROM public.catalog_item_working_drafts
      WHERE id = v_draft.id
        AND item_id = p_item_id
        AND organization_id = p_organization_id;

      RETURN jsonb_build_object('item_id', p_item_id);
  END CASE;

  RAISE EXCEPTION 'Unsupported editor action'
    USING ERRCODE = '22023';
END;
$$;

REVOKE ALL ON FUNCTION
  public.catalog_working_draft_editor_action(
    uuid, uuid, uuid, bigint, text, jsonb
  )
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
  public.catalog_working_draft_editor_action(
    uuid, uuid, uuid, bigint, text, jsonb
  )
TO authenticated;