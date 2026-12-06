-- One private working draft per existing product.
CREATE TABLE public.catalog_item_working_drafts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

  organization_id uuid NOT NULL,
  item_id uuid NOT NULL,

  base_snapshot jsonb NOT NULL,
  item_data jsonb NOT NULL,
  sections jsonb NOT NULL,
  images jsonb NOT NULL,

  revision bigint NOT NULL DEFAULT 1
    CHECK (revision > 0),

  created_by uuid REFERENCES auth.users(id)
    ON DELETE SET NULL,

  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),

  CONSTRAINT catalog_working_draft_item_fk
    FOREIGN KEY (item_id, organization_id)
    REFERENCES public.catalog_items (id, organization_id)
    ON DELETE CASCADE,

  CONSTRAINT catalog_working_draft_item_unique
    UNIQUE (item_id, organization_id),

  CONSTRAINT catalog_working_draft_identity_unique
    UNIQUE (id, item_id, organization_id),

  CONSTRAINT catalog_working_draft_snapshot_valid
    CHECK (
      jsonb_typeof(base_snapshot) = 'object'
      AND octet_length(base_snapshot::text) <= 1048576
    ),

  CONSTRAINT catalog_working_draft_item_data_valid
    CHECK (
      jsonb_typeof(item_data) = 'object'
      AND octet_length(item_data::text) <= 262144
    ),

  CONSTRAINT catalog_working_draft_sections_valid
    CHECK (
      jsonb_typeof(sections) = 'array'
      AND jsonb_array_length(sections) <= 30
      AND octet_length(sections::text) <= 524288
    ),

  CONSTRAINT catalog_working_draft_images_valid
    CHECK (
      jsonb_typeof(images) = 'array'
      AND jsonb_array_length(images) <= 20
      AND octet_length(images::text) <= 65536
    )
);

ALTER TABLE public.catalog_item_working_drafts
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.catalog_item_working_drafts
FROM PUBLIC, anon, authenticated, service_role;

GRANT SELECT ON public.catalog_item_working_drafts
TO authenticated;

CREATE POLICY "Catalog managers can read working drafts"
ON public.catalog_item_working_drafts
FOR SELECT
TO authenticated
USING (
  (SELECT private.can_manage_catalog(organization_id))
);

-- Capture live content for cloning and later conflict detection.
-- Timestamps unrelated to content are excluded.
CREATE FUNCTION private.catalog_item_edit_snapshot(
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
          to_jsonb(image) - 'created_at' - 'updated_at'
          ORDER BY image.position, image.created_at, image.id
        )
        FROM public.catalog_item_images AS image
        WHERE image.organization_id = i.organization_id
          AND image.item_id = i.id
      ),
      '[]'::jsonb
    )
  )
  FROM public.catalog_items AS i
  WHERE i.organization_id = p_organization_id
    AND i.id = p_item_id;
$$;

REVOKE ALL ON FUNCTION
  private.catalog_item_edit_snapshot(uuid, uuid)
FROM PUBLIC, anon, authenticated, service_role;

-- Start editing a published product, or resume its existing draft.
CREATE FUNCTION public.begin_catalog_item_working_draft(
  p_organization_id uuid,
  p_item_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_status text;
  v_draft_id uuid;
  v_snapshot jsonb;
  v_item jsonb;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  IF p_organization_id IS NULL OR p_item_id IS NULL THEN
    RAISE EXCEPTION 'Organization and catalog item are required'
      USING ERRCODE = '22023';
  END IF;

  IF NOT coalesce(
    private.can_manage_catalog(p_organization_id),
    false
  ) THEN
    RAISE EXCEPTION 'Catalog management access required'
      USING ERRCODE = '42501';
  END IF;

  -- Match the existing catalog allocation lock order.
  PERFORM 1
  FROM public.organizations
  WHERE id = p_organization_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Organization not found'
      USING ERRCODE = '42501';
  END IF;

  SELECT i.status
  INTO v_status
  FROM public.catalog_items AS i
  WHERE i.id = p_item_id
    AND i.organization_id = p_organization_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Catalog item not found or access denied'
      USING ERRCODE = '42501';
  END IF;

  IF v_status <> 'published' THEN
    RAISE EXCEPTION 'Working drafts require a published catalog item'
      USING ERRCODE = '22023';
  END IF;

  SELECT d.id
  INTO v_draft_id
  FROM public.catalog_item_working_drafts AS d
  WHERE d.item_id = p_item_id
    AND d.organization_id = p_organization_id;

  IF FOUND THEN
    RETURN v_draft_id;
  END IF;

  v_snapshot := private.catalog_item_edit_snapshot(
    p_organization_id,
    p_item_id
  );

  v_item := v_snapshot -> 'item';

  INSERT INTO public.catalog_item_working_drafts (
    organization_id,
    item_id,
    base_snapshot,
    item_data,
    sections,
    images,
    created_by
  )
  VALUES (
    p_organization_id,
    p_item_id,
    v_snapshot,
    jsonb_build_object(
      'template_version_id', v_item -> 'template_version_id',
      'name', v_item -> 'name',
      'slug', v_item -> 'slug',
      'summary', v_item -> 'summary',
      'attributes', v_item -> 'attributes',
      'price_mode', v_item -> 'price_mode',
      'price_cents', v_item -> 'price_cents',
      'currency', v_item -> 'currency'
    ),
    v_snapshot -> 'sections',
    v_snapshot -> 'images',
    v_actor
  )
  RETURNING id INTO v_draft_id;

  RETURN v_draft_id;
END;
$$;

REVOKE ALL ON FUNCTION
  public.begin_catalog_item_working_draft(uuid, uuid)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
  public.begin_catalog_item_working_draft(uuid, uuid)
TO authenticated;