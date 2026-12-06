-- NULL means an ordinary catalog image.
-- A non-NULL value means an upload belonging to a working draft.
ALTER TABLE public.catalog_item_images
ADD COLUMN working_draft_id uuid;

ALTER TABLE public.catalog_item_images
ADD CONSTRAINT catalog_image_working_draft_fk
FOREIGN KEY (
  working_draft_id,
  item_id,
  organization_id
)
REFERENCES public.catalog_item_working_drafts (
  id,
  item_id,
  organization_id
)
ON DELETE CASCADE;

CREATE INDEX catalog_images_working_draft_idx
ON public.catalog_item_images (working_draft_id)
WHERE working_draft_id IS NOT NULL;

-- Keep staged uploads out of the live-content snapshot.
-- Exclude the new column so existing base snapshots remain comparable.
CREATE OR REPLACE FUNCTION private.catalog_item_edit_snapshot(
  p_organization_id uuid,
  p_item_id uuid
)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'item',
    to_jsonb(i) - 'created_at' - 'updated_at',

    'sections',
    coalesce(
      (
        SELECT jsonb_agg(
          to_jsonb(s) - 'created_at' - 'updated_at'
          ORDER BY s.position, s.id
        )
        FROM public.catalog_item_sections AS s
        WHERE s.organization_id = i.organization_id
          AND s.item_id = i.id
      ),
      '[]'::jsonb
    ),

    'images',
    coalesce(
      (
        SELECT jsonb_agg(
          to_jsonb(image)
            - 'created_at'
            - 'updated_at'
            - 'working_draft_id'
          ORDER BY image.position, image.created_at, image.id
        )
        FROM public.catalog_item_images AS image
        WHERE image.organization_id = i.organization_id
          AND image.item_id = i.id
          AND image.working_draft_id IS NULL
      ),
      '[]'::jsonb
    )
  )
  FROM public.catalog_items AS i
  WHERE i.organization_id = p_organization_id
    AND i.id = p_item_id;
$$;

-- Preserve identity rules and enforce separate live/staged limits.
-- Workspace capacity still counts every reserved/stored file.
CREATE OR REPLACE FUNCTION private.guard_catalog_item_image()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_image_count integer;
  v_parent_status text;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.id IS DISTINCT FROM OLD.id
      OR NEW.organization_id IS DISTINCT FROM OLD.organization_id
      OR NEW.item_id IS DISTINCT FROM OLD.item_id
      OR NEW.file_extension IS DISTINCT FROM OLD.file_extension
    THEN
      RAISE EXCEPTION 'Image identity and file path cannot be changed'
        USING ERRCODE = '23514';
    END IF;

    IF NEW.working_draft_id IS DISTINCT FROM OLD.working_draft_id
      AND current_user IN ('authenticated', 'anon')
    THEN
      RAISE EXCEPTION 'Image publication requires the publishing workflow'
        USING ERRCODE = '23514';
    END IF;

    NEW.created_at := OLD.created_at;
  ELSE
    NEW.created_at := now();
  END IF;

  PERFORM 1
  FROM public.organizations
  WHERE id = NEW.organization_id
  FOR UPDATE;

  SELECT status
  INTO v_parent_status
  FROM public.catalog_items
  WHERE id = NEW.item_id
    AND organization_id = NEW.organization_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Catalog item not found or access denied'
      USING ERRCODE = '42501';
  END IF;

  IF NEW.working_draft_id IS NOT NULL THEN
    IF v_parent_status <> 'published' THEN
      RAISE EXCEPTION 'Working draft images require a published product'
        USING ERRCODE = '23514';
    END IF;

    IF NOT EXISTS (
      SELECT 1
      FROM public.catalog_item_working_drafts AS d
      WHERE d.id = NEW.working_draft_id
        AND d.item_id = NEW.item_id
        AND d.organization_id = NEW.organization_id
    ) THEN
      RAISE EXCEPTION 'Working draft not found or access denied'
        USING ERRCODE = '42501';
    END IF;
  ELSIF v_parent_status = 'published'
    AND current_user IN ('authenticated', 'anon')
  THEN
    RAISE EXCEPTION 'Published images must be changed through a working draft'
      USING ERRCODE = '23514';
  END IF;

  IF TG_OP = 'INSERT' THEN
    SELECT count(*)
    INTO v_image_count
    FROM public.catalog_item_images
    WHERE item_id = NEW.item_id
      AND organization_id = NEW.organization_id
      AND working_draft_id IS NOT DISTINCT FROM NEW.working_draft_id;

    IF v_image_count >= 20 THEN
      RAISE EXCEPTION 'A catalog item can have up to 20 images'
        USING ERRCODE = '23514';
    END IF;
  END IF;

  NEW.alt_text := btrim(NEW.alt_text);
  NEW.updated_at := now();

  RETURN NEW;
END;
$$;

-- Block direct deletion of a published image record.
-- The guarded publishing function will perform the final replacement.
CREATE FUNCTION private.guard_catalog_live_image_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
  IF OLD.working_draft_id IS NULL
    AND current_user IN ('authenticated', 'anon')
    AND EXISTS (
      SELECT 1
      FROM public.catalog_items AS i
      WHERE i.id = OLD.item_id
        AND i.organization_id = OLD.organization_id
        AND i.status = 'published'
    )
  THEN
    RAISE EXCEPTION 'Published images must be changed through a working draft'
      USING ERRCODE = '23514';
  END IF;

  RETURN OLD;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_catalog_live_image_delete()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER c_guard_catalog_live_image_delete
BEFORE DELETE ON public.catalog_item_images
FOR EACH ROW
EXECUTE FUNCTION private.guard_catalog_live_image_delete();

-- Working-draft uploads are visible only to catalog managers.
ALTER POLICY "Members can read catalog image records"
ON public.catalog_item_images
USING (
  (SELECT private.is_org_member(organization_id))
  AND (
    working_draft_id IS NULL
    OR (SELECT private.can_manage_catalog(organization_id))
  )
);

ALTER POLICY "Members can read catalog image files"
ON storage.objects
USING (
  bucket_id = 'catalog-images'
  AND EXISTS (
    SELECT 1
    FROM public.catalog_item_images AS image
    WHERE image.object_path = storage.objects.name
      AND private.is_org_member(image.organization_id)
      AND (
        image.working_draft_id IS NULL
        OR private.can_manage_catalog(image.organization_id)
      )
  )
);

-- Protect the actual published file, not just its gallery record.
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
      AND image.working_draft_id IS NULL
      AND item.status = 'published'
  )
);