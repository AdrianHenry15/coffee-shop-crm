-- Private receipts make imports resumable without overwriting existing items.
CREATE TABLE private.catalog_import_templates (
  organization_id uuid NOT NULL
    REFERENCES public.organizations(id) ON DELETE CASCADE,
  source text NOT NULL,
  source_key text NOT NULL,
  fields jsonb NOT NULL,
  template_id uuid NOT NULL,
  PRIMARY KEY (organization_id, source, source_key),
  FOREIGN KEY (template_id, organization_id)
    REFERENCES public.catalog_templates(id, organization_id)
    ON DELETE CASCADE
);

CREATE TABLE private.catalog_import_items (
  organization_id uuid NOT NULL
    REFERENCES public.organizations(id) ON DELETE CASCADE,
  source text NOT NULL,
  source_id text NOT NULL,
  payload jsonb NOT NULL,
  item_id uuid NOT NULL,
  PRIMARY KEY (organization_id, source, source_id),
  FOREIGN KEY (item_id, organization_id)
    REFERENCES public.catalog_items(id, organization_id)
    ON DELETE CASCADE
);

ALTER TABLE private.catalog_import_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.catalog_import_items ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON private.catalog_import_templates,
  private.catalog_import_items
FROM PUBLIC, anon, authenticated, service_role;


CREATE FUNCTION public.import_catalog_draft(
  p_organization_id uuid,
  p_source text,
  p_template jsonb,
  p_item jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_template_key text;
  v_source_id text;
  v_template_id uuid;
  v_version_id uuid;
  v_item_id uuid;
  v_saved_fields jsonb;
  v_saved_payload jsonb;
  v_section jsonb;
  v_image jsonb;
  v_position integer;
  v_extension text;
BEGIN
  IF (SELECT auth.uid()) IS NULL
    OR NOT private.can_manage_catalog(p_organization_id)
  THEN
    RAISE EXCEPTION 'Catalog management access required'
      USING ERRCODE = '42501';
  END IF;

  IF NOT public.has_current_legal_acceptance() THEN
    RAISE EXCEPTION 'Current legal acceptance is required'
      USING ERRCODE = '42501';
  END IF;

  -- Serialize allocations and retry checks within this workspace.
  PERFORM 1
  FROM public.organizations
  WHERE id = p_organization_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Organization not found'
      USING ERRCODE = 'P0002';
  END IF;

  IF p_source IS NULL
    OR p_source !~ '^[a-z0-9][a-z0-9_-]{0,99}$'
    OR jsonb_typeof(p_template) IS DISTINCT FROM 'object'
    OR jsonb_typeof(p_item) IS DISTINCT FROM 'object'
  THEN
    RAISE EXCEPTION 'Invalid catalog import'
      USING ERRCODE = '22023';
  END IF;

  IF octet_length(p_template::text) > 131072
    OR octet_length(p_item::text) > 1048576
  THEN
    RAISE EXCEPTION 'Catalog import payload is too large'
      USING ERRCODE = '22023';
  END IF;

  v_template_key := p_template ->> 'key';
  v_source_id := p_item ->> 'sourceId';

  IF v_template_key IS NULL
    OR v_template_key !~ '^[a-z][a-z0-9_]{0,63}$'
    OR v_source_id IS NULL
    OR length(v_source_id) NOT BETWEEN 1 AND 120
    OR p_item ->> 'templateKey' IS DISTINCT FROM v_template_key
    OR p_template ->> 'kind' IS DISTINCT FROM 'product'
    OR p_item ->> 'status' IS DISTINCT FROM 'draft'
    OR p_item ->> 'price_mode' IS DISTINCT FROM 'quote'
    OR p_item ->> 'currency' IS DISTINCT FROM 'USD'
    OR (
      p_item ? 'price_cents'
      AND p_item -> 'price_cents' <> 'null'::jsonb
    )
    OR jsonb_typeof(p_template -> 'fields') IS DISTINCT FROM 'array'
    OR jsonb_typeof(p_item -> 'attributes') IS DISTINCT FROM 'object'
    OR jsonb_typeof(p_item -> 'sections') IS DISTINCT FROM 'array'
    OR jsonb_typeof(p_item -> 'images') IS DISTINCT FROM 'array'
  THEN
    RAISE EXCEPTION 'Invalid catalog import structure'
      USING ERRCODE = '22023';
  END IF;

  IF jsonb_array_length(p_template -> 'fields') > 50
    OR jsonb_array_length(p_item -> 'sections') > 30
    OR jsonb_array_length(p_item -> 'images') > 20
  THEN
    RAISE EXCEPTION 'Catalog import exceeds per-item limits'
      USING ERRCODE = '22023';
  END IF;

  SELECT receipt.item_id, receipt.payload
  INTO v_item_id, v_saved_payload
  FROM private.catalog_import_items AS receipt
  WHERE receipt.organization_id = p_organization_id
    AND receipt.source = p_source
    AND receipt.source_id = v_source_id;

  IF FOUND THEN
    IF v_saved_payload IS DISTINCT FROM p_item THEN
      RAISE EXCEPTION
        'This source item was already imported with different content'
        USING ERRCODE = '22023';
    END IF;

    -- Never overwrite product edits made after the original import.
    RETURN v_item_id;
  END IF;

  SELECT receipt.template_id, receipt.fields
  INTO v_template_id, v_saved_fields
  FROM private.catalog_import_templates AS receipt
  WHERE receipt.organization_id = p_organization_id
    AND receipt.source = p_source
    AND receipt.source_key = v_template_key;

  IF FOUND THEN
    IF v_saved_fields IS DISTINCT FROM p_template -> 'fields' THEN
      RAISE EXCEPTION 'Imported template definitions have changed'
        USING ERRCODE = '22023';
    END IF;
  ELSE
    v_template_id := public.create_catalog_template(
      p_organization_id,
      p_template ->> 'name',
      'Imported website catalog template',
      'product',
      p_template -> 'fields'
    );

    INSERT INTO private.catalog_import_templates (
      organization_id, source, source_key, fields, template_id
    )
    VALUES (
      p_organization_id,
      p_source,
      v_template_key,
      p_template -> 'fields',
      v_template_id
    );
  END IF;

  SELECT version.id
  INTO v_version_id
  FROM public.catalog_template_versions AS version
  JOIN public.catalog_templates AS template
    ON template.id = version.template_id
    AND template.organization_id = version.organization_id
  WHERE version.organization_id = p_organization_id
    AND version.template_id = v_template_id
    AND version.status = 'active'
    AND version.fields = p_template -> 'fields'
    AND template.archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Imported template is no longer available'
      USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.catalog_items (
    organization_id, template_version_id,
    name, slug, summary, attributes,
    status, price_mode, price_cents, currency
  )
  VALUES (
    p_organization_id,
    v_version_id,
    p_item ->> 'name',
    p_item ->> 'slug',
    NULLIF(p_item ->> 'summary', ''),
    p_item -> 'attributes',
    'draft',
    'quote',
    NULL,
    'USD'
  )
  RETURNING id INTO v_item_id;

  v_position := 0;

  FOR v_section IN
    SELECT value FROM jsonb_array_elements(p_item -> 'sections')
  LOOP
    INSERT INTO public.catalog_item_sections (
      organization_id, item_id, kind, title, position, content
    )
    VALUES (
      p_organization_id,
      v_item_id,
      v_section ->> 'kind',
      v_section ->> 'title',
      v_position,
      v_section -> 'content'
    );

    v_position := v_position + 1;
  END LOOP;

  v_position := 0;

  FOR v_image IN
    SELECT value FROM jsonb_array_elements(p_item -> 'images')
  LOOP
    v_extension := CASE v_image ->> 'contentType'
      WHEN 'image/jpeg' THEN 'jpg'
      WHEN 'image/png' THEN 'png'
      WHEN 'image/webp' THEN 'webp'
      ELSE NULL
    END;

    IF v_extension IS NULL
      OR v_image ->> 'sha256' IS NULL
      OR (v_image ->> 'sha256') !~ '^[0-9a-f]{64}$'
    THEN
      RAISE EXCEPTION 'Invalid imported image'
        USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.catalog_item_images (
      organization_id, item_id,
      file_extension, position, alt_text
    )
    VALUES (
      p_organization_id,
      v_item_id,
      v_extension,
      v_position,
      coalesce(v_image ->> 'altText', '')
    );

    v_position := v_position + 1;
  END LOOP;

  INSERT INTO private.catalog_import_items (
    organization_id, source, source_id, payload, item_id
  )
  VALUES (
    p_organization_id, p_source, v_source_id, p_item, v_item_id
  );

  RETURN v_item_id;
END;
$$;

REVOKE ALL ON FUNCTION public.import_catalog_draft(
  uuid, text, jsonb, jsonb
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.import_catalog_draft(
  uuid, text, jsonb, jsonb
)
TO authenticated;