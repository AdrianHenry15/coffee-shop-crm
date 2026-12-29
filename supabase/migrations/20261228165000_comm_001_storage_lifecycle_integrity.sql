BEGIN;

-- COMM-001-B-DEFECT-001
-- Preserve deleted paths without charging unused reservations.

ALTER TABLE private.catalog_image_cleanup_jobs
ADD COLUMN reservation_only boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION private.queue_deleted_catalog_image()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
    INSERT INTO private.catalog_image_cleanup_jobs (
        object_path,
        organization_id,
        reservation_only
    )
    VALUES (
        OLD.object_path,
        OLD.organization_id,
        NOT EXISTS (
            SELECT 1
            FROM storage.objects AS object
            WHERE object.bucket_id = 'catalog-images'
              AND object.name = OLD.object_path
        )
    )
    ON CONFLICT (object_path) DO NOTHING;

    RETURN OLD;
END;
$function$;

CREATE OR REPLACE FUNCTION private.get_catalog_image_slots_used(p_organization_id uuid)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT count(*)
  FROM (
    SELECT image.object_path AS path
    FROM public.catalog_item_images AS image
    WHERE image.organization_id = p_organization_id

    UNION

    SELECT object.name AS path
    FROM storage.objects AS object
    WHERE object.bucket_id = 'catalog-images'
      AND split_part(object.name, '/', 1) =
        p_organization_id::text

    UNION

    SELECT job.object_path AS path
    FROM private.catalog_image_cleanup_jobs AS job
    WHERE job.organization_id = p_organization_id
      AND job.completed_at IS NULL
      AND NOT job.reservation_only
  ) AS charged_paths;
$function$;

CREATE OR REPLACE FUNCTION private.get_catalog_storage_bytes_used(p_organization_id uuid)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    WITH charged_paths AS (
        SELECT image.object_path AS path
        FROM public.catalog_item_images AS image
        WHERE image.organization_id = p_organization_id

        UNION

        SELECT object.name AS path
        FROM storage.objects AS object
        WHERE object.bucket_id = 'catalog-images'
          AND split_part(object.name, '/', 1) =
              p_organization_id::text

        UNION

        SELECT job.object_path AS path
        FROM private.catalog_image_cleanup_jobs AS job
        WHERE job.organization_id = p_organization_id
          AND job.completed_at IS NULL
          AND NOT job.reservation_only
    )
    SELECT coalesce(
        sum(
            CASE
                WHEN object.metadata ->> 'size'
                    ~ '^[0-9]{1,15}$'
                THEN
                    (object.metadata ->> 'size')::bigint
                ELSE
                    5242880::bigint
            END
        ),
        0
    )::bigint
    FROM charged_paths AS charged
    LEFT JOIN storage.objects AS object
        ON object.bucket_id = 'catalog-images'
       AND object.name = charged.path;
$function$;

CREATE OR REPLACE FUNCTION public.claim_catalog_image_cleanup(p_limit integer DEFAULT 100)
 RETURNS TABLE(object_path text, lease_token uuid)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_candidate record;
  v_token uuid := gen_random_uuid();
BEGIN
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 100 THEN
    RAISE EXCEPTION 'Cleanup batch size must be between 1 and 100'
      USING ERRCODE = '22023';
  END IF;

  -- Recover late-arriving files associated with completed jobs.
  UPDATE private.catalog_image_cleanup_jobs AS job
  SET completed_at = NULL,
      reservation_only = false,
      lease_token = NULL,
      lease_until = NULL,
      not_before = clock_timestamp() + interval '24 hours'
  FROM (
    SELECT existing.object_path
    FROM private.catalog_image_cleanup_jobs AS existing
    WHERE existing.completed_at IS NOT NULL
      AND EXISTS (
        SELECT 1
        FROM storage.objects AS object
        WHERE object.bucket_id = 'catalog-images'
          AND object.name = existing.object_path
      )
      AND NOT EXISTS (
        SELECT 1
        FROM public.catalog_item_images AS image
        WHERE image.object_path = existing.object_path
      )
    ORDER BY existing.completed_at, existing.object_path
    LIMIT p_limit
    FOR UPDATE OF existing SKIP LOCKED
  ) AS late
  WHERE job.object_path = late.object_path;

  -- Remove old completed tombstones in bounded batches.
  DELETE FROM private.catalog_image_cleanup_jobs AS job
  USING (
    SELECT existing.object_path
    FROM private.catalog_image_cleanup_jobs AS existing
    WHERE existing.completed_at <
      clock_timestamp() - interval '7 days'
      AND NOT EXISTS (
        SELECT 1
        FROM storage.objects AS object
        WHERE object.bucket_id = 'catalog-images'
          AND object.name = existing.object_path
      )
      AND NOT EXISTS (
        SELECT 1
        FROM public.catalog_item_images AS image
        WHERE image.object_path = existing.object_path
      )
    ORDER BY existing.completed_at, existing.object_path
    LIMIT p_limit
    FOR UPDATE SKIP LOCKED
  ) AS expired
  WHERE job.object_path = expired.object_path;

  -- Release abandoned reservations only when no file exists.
  FOR v_candidate IN
    SELECT image.id, image.organization_id
    FROM public.catalog_item_images AS image
    WHERE image.created_at <
      clock_timestamp() - interval '24 hours'
      AND NOT EXISTS (
        SELECT 1
        FROM storage.objects AS object
        WHERE object.bucket_id = 'catalog-images'
          AND object.name = image.object_path
      )
    ORDER BY image.created_at, image.id
    LIMIT p_limit
  LOOP
    PERFORM 1
    FROM public.organizations
    WHERE id = v_candidate.organization_id
    FOR UPDATE SKIP LOCKED;

    IF NOT FOUND THEN
      CONTINUE;
    END IF;

    -- Recheck after obtaining the organization lock.
    DELETE FROM public.catalog_item_images AS image
    WHERE image.id = v_candidate.id
      AND image.organization_id = v_candidate.organization_id
      AND image.created_at <
        clock_timestamp() - interval '24 hours'
      AND NOT EXISTS (
        SELECT 1
        FROM storage.objects AS object
        WHERE object.bucket_id = 'catalog-images'
          AND object.name = image.object_path
      );
  END LOOP;

  -- Discover older orphan files, including files predating
  -- installation of the deletion queue trigger.
  FOR v_candidate IN
    SELECT
      object.name AS path,
      split_part(object.name, '/', 1)::uuid AS organization_id
    FROM storage.objects AS object
    WHERE object.bucket_id = 'catalog-images'
      AND object.created_at <
        clock_timestamp() - interval '24 hours'
      AND object.name ~
        '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|png|webp)$'
      AND NOT EXISTS (
        SELECT 1
        FROM public.catalog_item_images AS image
        WHERE image.object_path = object.name
      )
      AND NOT EXISTS (
        SELECT 1
        FROM private.catalog_image_cleanup_jobs AS job
        WHERE job.object_path = object.name
      )
    ORDER BY object.created_at, object.name
    LIMIT p_limit
  LOOP
    -- Deleted organizations have no row to lock.
    IF EXISTS (
      SELECT 1
      FROM public.organizations
      WHERE id = v_candidate.organization_id
    ) THEN
      PERFORM 1
      FROM public.organizations
      WHERE id = v_candidate.organization_id
      FOR UPDATE SKIP LOCKED;

      IF NOT FOUND THEN
        CONTINUE;
      END IF;
    END IF;

    INSERT INTO private.catalog_image_cleanup_jobs (
      object_path,
      organization_id,
      not_before
    )
    SELECT
      v_candidate.path,
      v_candidate.organization_id,
      clock_timestamp()
    WHERE EXISTS (
      SELECT 1
      FROM storage.objects AS object
      WHERE object.bucket_id = 'catalog-images'
        AND object.name = v_candidate.path
        AND object.created_at <
          clock_timestamp() - interval '24 hours'
    )
    AND NOT EXISTS (
      SELECT 1
      FROM public.catalog_item_images AS image
      WHERE image.object_path = v_candidate.path
    )
    ON CONFLICT ON CONSTRAINT catalog_image_cleanup_jobs_pkey DO NOTHING;
  END LOOP;

  -- Lease jobs so overlapping cron requests do not share work.
  RETURN QUERY
  WITH candidates AS (
    SELECT job.object_path
    FROM private.catalog_image_cleanup_jobs AS job
    WHERE job.completed_at IS NULL
      AND job.not_before <= clock_timestamp()
      AND (
        job.lease_until IS NULL
        OR job.lease_until <= clock_timestamp()
      )
      AND NOT EXISTS (
        SELECT 1
        FROM public.catalog_item_images AS image
        WHERE image.object_path = job.object_path
      )
    ORDER BY job.not_before, job.object_path
    LIMIT p_limit
    FOR UPDATE OF job SKIP LOCKED
  )
  UPDATE private.catalog_image_cleanup_jobs AS job
  SET
    lease_token = v_token,
    lease_until = clock_timestamp() + interval '10 minutes',
    attempts = job.attempts + 1
  FROM candidates
  WHERE job.object_path = candidates.object_path
  RETURNING job.object_path, job.lease_token;
END;
$function$;

COMMIT;