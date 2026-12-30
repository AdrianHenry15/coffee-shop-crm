BEGIN;

-- COMM-001-B-DEFECT-002
-- Reject upload authorization when the reservation
-- is already exclusively locked by another transaction.

CREATE OR REPLACE FUNCTION private.can_upload_catalog_image(p_object_path text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_organization_id uuid;
  v_limit integer;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RETURN false;
  END IF;

  SELECT image.organization_id
  INTO v_organization_id
  FROM public.catalog_item_images AS image
  WHERE image.object_path = p_object_path;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  IF NOT private.can_manage_catalog(v_organization_id) THEN
    RETURN false;
  END IF;

  PERFORM 1
  FROM public.organizations
  WHERE id = v_organization_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  PERFORM 1
  FROM public.catalog_item_images AS image
  WHERE image.object_path = p_object_path
    AND image.organization_id = v_organization_id
    AND image.created_at >
      clock_timestamp() - interval '1 hour'
  FOR SHARE SKIP LOCKED;
  IF NOT FOUND THEN
    RETURN false;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM private.catalog_image_cleanup_jobs AS job
    WHERE job.object_path = p_object_path
  ) THEN
    RETURN false;
  END IF;

  v_limit := private.get_catalog_capacity_limit(
    v_organization_id,
    'image_slots'
  );

  RETURN private.get_catalog_image_slots_used(
    v_organization_id
  ) <= v_limit
  AND private.get_catalog_storage_bytes_used(
    v_organization_id
  ) <= private.get_catalog_storage_limit(
    v_organization_id
  );
END;
$function$
;

COMMIT;