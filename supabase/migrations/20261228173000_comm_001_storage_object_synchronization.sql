BEGIN;

-- Compatibility contract:
-- Supabase Storage v1.84.19 and v1.100.0
-- ASCII catalog object paths only.
-- Revalidate before Storage API upgrades.

CREATE FUNCTION private.catalog_storage_object_lock_key(
    p_object_path text
)
RETURNS bigint
LANGUAGE plpgsql
IMMUTABLE
STRICT
SET search_path = ''
AS $function$
DECLARE
    v_input text := 'catalog-images/' || p_object_path;
    v_hash bigint := 5381;
    v_index integer;
    v_code integer;
BEGIN
    FOR v_index IN 1..pg_catalog.char_length(v_input)
    LOOP
        v_code := pg_catalog.ascii(
            pg_catalog.substr(v_input, v_index, 1)
        );

        IF v_code > 127 THEN
            RAISE EXCEPTION
                'Non-ASCII catalog storage lock input';
        END IF;

        v_hash :=
            ((v_hash * 33) # v_code::bigint)
            & 4294967295::bigint;
    END LOOP;

    RETURN v_hash;
END;
$function$;

REVOKE ALL ON FUNCTION
    private.catalog_storage_object_lock_key(text)
FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.guard_catalog_image_cleanup()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_path text;
BEGIN
  IF TG_OP = 'DELETE' THEN

        IF NOT pg_catalog.pg_try_advisory_xact_lock(
            private.catalog_storage_object_lock_key(
                OLD.object_path
            )
        ) THEN
            RAISE EXCEPTION USING
                ERRCODE = '55P03',
                MESSAGE = 'Catalog image operation in progress. Retry deletion.';
        END IF;

    PERFORM 1
    FROM public.organizations
    WHERE id = OLD.organization_id
    FOR UPDATE;

    RETURN OLD;
  END IF;

  -- Generated columns are not populated yet in BEFORE triggers.
  v_path :=
    NEW.organization_id::text || '/' ||
    NEW.item_id::text || '/' ||
    NEW.id::text || '.' || NEW.file_extension;

  IF EXISTS (
    SELECT 1
    FROM private.catalog_image_cleanup_jobs AS job
    WHERE job.object_path = v_path
  ) THEN
    RAISE EXCEPTION 'A deleted image path cannot be reused'
      USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$function$;

COMMIT;

