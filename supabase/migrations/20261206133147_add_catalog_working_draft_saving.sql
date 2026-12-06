CREATE FUNCTION public.save_catalog_item_working_draft(
  p_organization_id uuid,
  p_item_id uuid,
  p_expected_revision bigint,
  p_item_data jsonb,
  p_sections jsonb
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_live public.catalog_items%ROWTYPE;
  v_draft public.catalog_item_working_drafts%ROWTYPE;
  v_fields jsonb;
  v_section jsonb;
  v_sections jsonb := '[]'::jsonb;
  v_next_revision bigint;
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

  IF p_item_data IS NULL
    OR jsonb_typeof(p_item_data) IS DISTINCT FROM 'object'
    OR octet_length(p_item_data::text) > 262144
  THEN
    RAISE EXCEPTION 'Invalid draft item data'
      USING ERRCODE = '22023';
  END IF;

  IF NOT extensions.jsonb_matches_schema(
    '{
      "type": "object",
      "additionalProperties": false,
      "required": [
        "template_version_id",
        "name",
        "slug",
        "summary",
        "attributes",
        "price_mode",
        "price_cents",
        "currency"
      ],
      "properties": {
        "template_version_id": {
          "type": "string",
          "pattern": "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
        },
        "name": {
          "type": "string",
          "minLength": 1,
          "maxLength": 200
        },
        "slug": {
          "type": "string",
          "minLength": 1,
          "maxLength": 120,
          "pattern": "^[a-z0-9]+(-[a-z0-9]+)*$"
        },
        "summary": {
          "type": ["string", "null"],
          "maxLength": 500
        },
        "attributes": {
          "type": "object"
        },
        "price_mode": {
          "type": "string",
          "enum": ["quote", "fixed", "starting_at"]
        },
        "price_cents": {
          "type": ["integer", "null"],
          "minimum": 0,
          "maximum": 9007199254740991
        },
        "currency": {
          "type": "string",
          "pattern": "^[A-Z]{3}$"
        }
      }
    }'::json,
    p_item_data
  ) THEN
    RAISE EXCEPTION 'Check the draft name, URL, pricing, and fields'
      USING ERRCODE = '22023';
  END IF;

  IF length(btrim(p_item_data ->> 'name')) = 0 THEN
    RAISE EXCEPTION 'A product name is required'
      USING ERRCODE = '22023';
  END IF;

  IF (
    p_item_data ->> 'price_mode' = 'quote'
    AND p_item_data -> 'price_cents' <> 'null'::jsonb
  ) OR (
    p_item_data ->> 'price_mode' <> 'quote'
    AND p_item_data -> 'price_cents' = 'null'::jsonb
  ) THEN
    RAISE EXCEPTION 'Price does not match the pricing option'
      USING ERRCODE = '22023';
  END IF;

  IF octet_length(
    (p_item_data -> 'attributes')::text
  ) > 131072 THEN
    RAISE EXCEPTION 'Custom field data is too large'
      USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_each(p_item_data -> 'attributes') AS attribute
    WHERE jsonb_typeof(attribute.value) NOT IN (
      'string', 'number', 'boolean', 'array'
    )
    OR CASE
      WHEN jsonb_typeof(attribute.value) = 'array' THEN
        EXISTS (
          SELECT 1
          FROM jsonb_array_elements(attribute.value) AS entry(value)
          WHERE jsonb_typeof(entry.value) <> 'string'
        )
      ELSE false
    END
  ) THEN
    RAISE EXCEPTION 'Custom fields contain unsupported values'
      USING ERRCODE = '22023';
  END IF;

  IF p_sections IS NULL
    OR jsonb_typeof(p_sections) IS DISTINCT FROM 'array'
    OR octet_length(p_sections::text) > 524288
  THEN
    RAISE EXCEPTION 'Invalid draft content sections'
      USING ERRCODE = '22023';
  END IF;

  IF NOT extensions.jsonb_matches_schema(
    '{
      "type": "array",
      "maxItems": 30,
      "items": {
        "type": "object",
        "additionalProperties": false,
        "required": ["id", "title", "kind", "content"],
        "properties": {
          "id": {
            "type": "string",
            "pattern": "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
          },
          "title": {
            "type": "string",
            "minLength": 1,
            "maxLength": 100
          },
          "kind": {
            "type": "string",
            "enum": ["text", "list", "specifications"]
          },
          "content": {
            "type": "object"
          }
        },
        "oneOf": [
          {
            "properties": {
              "kind": {"enum": ["text"]},
              "content": {
                "type": "object",
                "additionalProperties": false,
                "required": ["text"],
                "properties": {
                  "text": {
                    "type": "string",
                    "minLength": 1,
                    "maxLength": 20000
                  }
                }
              }
            }
          },
          {
            "properties": {
              "kind": {"enum": ["list"]},
              "content": {
                "type": "object",
                "additionalProperties": false,
                "required": ["items"],
                "properties": {
                  "items": {
                    "type": "array",
                    "minItems": 1,
                    "maxItems": 100,
                    "items": {
                      "type": "string",
                      "minLength": 1,
                      "maxLength": 1000
                    }
                  }
                }
              }
            }
          },
          {
            "properties": {
              "kind": {"enum": ["specifications"]},
              "content": {
                "type": "object",
                "additionalProperties": false,
                "required": ["field_keys"],
                "properties": {
                  "field_keys": {
                    "type": "array",
                    "minItems": 1,
                    "maxItems": 50,
                    "uniqueItems": true,
                    "items": {
                      "type": "string",
                      "pattern": "^[a-z][a-z0-9_]{0,63}$"
                    }
                  }
                }
              }
            }
          }
        ]
      }
    }'::json,
    p_sections
  ) THEN
    RAISE EXCEPTION 'Check the content section titles and values'
      USING ERRCODE = '22023';
  END IF;

  IF (
    SELECT count(*)
    FROM jsonb_array_elements(p_sections)
  ) <> (
    SELECT count(DISTINCT lower(section ->> 'id'))
    FROM jsonb_array_elements(p_sections) AS section
  ) THEN
    RAISE EXCEPTION 'Content section identifiers must be unique'
      USING ERRCODE = '22023';
  END IF;

  -- Use the same lock order as working-draft creation.
  PERFORM 1
  FROM public.organizations
  WHERE id = p_organization_id
  FOR UPDATE;

  SELECT * INTO v_live
  FROM public.catalog_items
  WHERE id = p_item_id
    AND organization_id = p_organization_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Catalog item not found or access denied'
      USING ERRCODE = '42501';
  END IF;

  IF v_live.status <> 'published' THEN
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

  IF (p_item_data ->> 'template_version_id')::uuid
    IS DISTINCT FROM v_live.template_version_id
  THEN
    RAISE EXCEPTION 'The product template cannot change here'
      USING ERRCODE = '22023';
  END IF;

  -- Preserve existing website links during this editing workflow.
  IF p_item_data ->> 'slug' IS DISTINCT FROM v_live.slug THEN
    RAISE EXCEPTION 'The published product URL cannot change here'
      USING ERRCODE = '22023';
  END IF;

  SELECT fields INTO v_fields
  FROM public.catalog_template_versions
  WHERE id = v_live.template_version_id
    AND organization_id = p_organization_id;

  FOR v_section IN
    SELECT value FROM jsonb_array_elements(p_sections)
  LOOP
    IF length(btrim(v_section ->> 'title')) = 0 THEN
      RAISE EXCEPTION 'A content section title is required'
        USING ERRCODE = '22023';
    END IF;

    IF v_section ->> 'kind' = 'specifications'
      AND EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(
          v_section -> 'content' -> 'field_keys'
        ) AS selected(field_key)
        WHERE NOT EXISTS (
          SELECT 1
          FROM jsonb_array_elements(v_fields) AS definition(field)
          WHERE definition.field ->> 'key' = selected.field_key
        )
      )
    THEN
      RAISE EXCEPTION 'A specification field is not in this template'
        USING ERRCODE = '22023';
    END IF;

    v_sections := v_sections || jsonb_build_array(
      jsonb_build_object(
        'id', lower(v_section ->> 'id'),
        'title', btrim(v_section ->> 'title'),
        'kind', v_section -> 'kind',
        'content', v_section -> 'content'
      )
    );
  END LOOP;

  UPDATE public.catalog_item_working_drafts
  SET
    item_data = jsonb_set(
      p_item_data,
      '{name}',
      to_jsonb(btrim(p_item_data ->> 'name'))
    ),
    sections = v_sections,
    revision = revision + 1,
    updated_at = clock_timestamp()
  WHERE id = v_draft.id
    AND organization_id = p_organization_id
  RETURNING revision INTO v_next_revision;

  RETURN v_next_revision;
END;
$$;

REVOKE ALL ON FUNCTION
  public.save_catalog_item_working_draft(
    uuid, uuid, bigint, jsonb, jsonb
  )
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
  public.save_catalog_item_working_draft(
    uuid, uuid, bigint, jsonb, jsonb
  )
TO authenticated;