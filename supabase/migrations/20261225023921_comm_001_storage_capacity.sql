BEGIN;

CREATE TABLE private.commercial_storage_limits (
    plan_id text PRIMARY KEY
        REFERENCES public.billing_plans(id),
    max_bytes bigint NOT NULL
        CHECK (max_bytes > 0)
);

ALTER TABLE private.commercial_storage_limits
    ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON private.commercial_storage_limits
    FROM PUBLIC, anon, authenticated, service_role;

INSERT INTO private.commercial_storage_limits (
    plan_id,
    max_bytes
)
VALUES
    ('free', 100000000),
    ('starter', 1000000000),
    ('pro', 5000000000);

CREATE FUNCTION private.get_catalog_storage_bytes_used(
    p_organization_id uuid
)
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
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

REVOKE ALL ON FUNCTION
    private.get_catalog_storage_bytes_used(uuid)
    FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION private.get_catalog_storage_limit(
    p_organization_id uuid
)
RETURNS bigint
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_plan text;
    v_status text;
    v_limit bigint;
    v_image_slots integer;
    v_legacy boolean;
    v_partner boolean;
BEGIN
    SELECT s.plan_id, s.status, l.max_bytes
    INTO v_plan, v_status, v_limit
    FROM public.organization_subscriptions AS s
    JOIN private.commercial_storage_limits AS l
        ON l.plan_id = s.plan_id
    WHERE s.organization_id = p_organization_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Storage subscription configuration not found'
            USING ERRCODE = 'P0001';
    END IF;

    v_image_slots := private.get_catalog_capacity_limit(
        p_organization_id,
        'image_slots'
    );

    IF v_status NOT IN ('active', 'trialing') THEN
        RETURN v_image_slots::bigint * 5242880;
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM private.legacy_subscription_entitlements AS e
        JOIN public.organization_subscriptions AS s
            ON s.organization_id = e.organization_id
        WHERE e.organization_id = p_organization_id
          AND e.plan_id = s.plan_id
          AND e.stripe_subscription_id = s.stripe_subscription_id
    )
    INTO v_legacy;

    v_partner :=
        private.has_crm_partner_access(p_organization_id)
        OR private.get_organization_benefit_level(
            p_organization_id
        ) IN ('partner', 'partner_plus');

    IF v_legacy OR v_partner THEN
        v_limit := greatest(
            v_limit,
            v_image_slots::bigint * 5242880
        );
    END IF;

    RETURN v_limit;
END;
$function$;

REVOKE ALL ON FUNCTION
    private.get_catalog_storage_limit(uuid)
    FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.enforce_catalog_capacity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_resource text;
  v_limit integer;
  v_count bigint;
BEGIN
  -- Authenticated callers must have catalog-management access.
  -- Privileged migrations and service operations may have no
  -- auth.uid(), but still receive the same capacity checks.
  IF (SELECT auth.uid()) IS NOT NULL
    AND NOT private.can_manage_catalog(NEW.organization_id)
  THEN
    RAISE EXCEPTION 'Catalog management access required'
      USING ERRCODE = '42501';
  END IF;

  PERFORM 1
  FROM public.organizations
  WHERE id = NEW.organization_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Organization not found'
      USING ERRCODE = '23503';
  END IF;

  v_resource := CASE TG_TABLE_NAME
    WHEN 'catalog_templates' THEN 'templates'
    WHEN 'catalog_template_versions' THEN 'template_versions'
    WHEN 'catalog_items' THEN 'items'
    WHEN 'catalog_item_images' THEN 'image_slots'
    WHEN 'catalog_item_sections' THEN 'sections'
    ELSE NULL
  END;

  IF v_resource IS NULL THEN
    RAISE EXCEPTION 'Unsupported catalog resource'
      USING ERRCODE = '22023';
  END IF;

  v_limit := private.get_catalog_capacity_limit(
    NEW.organization_id,
    v_resource
  );

  CASE TG_TABLE_NAME
    WHEN 'catalog_templates' THEN
      SELECT count(*) INTO v_count
      FROM public.catalog_templates
      WHERE organization_id = NEW.organization_id;

    WHEN 'catalog_template_versions' THEN
      SELECT count(*) INTO v_count
      FROM public.catalog_template_versions
      WHERE organization_id = NEW.organization_id
        AND template_id = NEW.template_id;

    WHEN 'catalog_items' THEN
      SELECT count(*) INTO v_count
      FROM public.catalog_items
      WHERE organization_id = NEW.organization_id;

    WHEN 'catalog_item_images' THEN
      v_count := private.get_catalog_image_slots_used(
        NEW.organization_id
      );

    WHEN 'catalog_item_sections' THEN
      SELECT count(*) INTO v_count
      FROM public.catalog_item_sections
      WHERE organization_id = NEW.organization_id
        AND item_id = NEW.item_id;
  END CASE;

  IF v_count >= v_limit THEN
    RAISE EXCEPTION 'Catalog limit reached for %', v_resource
      USING ERRCODE = 'P0001';
  END IF;

  IF TG_TABLE_NAME = 'catalog_item_images' THEN
    IF private.get_catalog_storage_bytes_used(
        NEW.organization_id
    ) + 5242880::bigint >
        private.get_catalog_storage_limit(
            NEW.organization_id
        )
    THEN
      RAISE EXCEPTION 'Catalog storage limit reached'
        USING ERRCODE = 'P0001';
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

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
  FOR SHARE;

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
$function$;

COMMIT;
