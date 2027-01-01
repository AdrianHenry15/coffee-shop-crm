BEGIN;

CREATE FUNCTION public.commerce_get_dashboard(
    p_slug text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_org uuid;
    v_result jsonb;
BEGIN

    SELECT id INTO v_org
    FROM public.organizations
    WHERE slug = p_slug;

    IF v_org IS NULL
       OR NOT coalesce(private.can_manage_catalog(v_org), false)
    THEN
        RAISE EXCEPTION 'Commerce dashboard unavailable'
            USING ERRCODE = '42501';
    END IF;

    SELECT jsonb_build_object(
        'organizationId', v_org,

        'storefronts', (
            SELECT count(*)
            FROM public.commerce_storefronts
            WHERE organization_id = v_org
        ),

        'suppliers', (
            SELECT count(*)
            FROM public.commerce_suppliers
            WHERE organization_id = v_org
        ),

        'orders', (
            SELECT count(*)
            FROM public.commerce_orders
            WHERE organization_id = v_org
        ),

        'products', coalesce((
            SELECT jsonb_agg(
                jsonb_build_object(
                    'id', p.id,
                    'name', c.name,
                    'status', p.status,
                    'storefront', s.name,

                    'variants', coalesce((
                        SELECT jsonb_agg(
                            jsonb_build_object(
                                'id', v.id,
                                'name', v.name,
                                'sku', v.sku,
                                'status', v.status,
                                'priceCents', v.price_cents,
                                'attributes', v.attributes,
                                'costCents', mapping.unit_cost_cents
                            )
                            ORDER BY v.price_cents, v.name
                        )
                        FROM public.commerce_variants v

                        LEFT JOIN LATERAL (
                            SELECT m.unit_cost_cents
                            FROM public.commerce_supplier_skus m
                            WHERE m.variant_id = v.id
                              AND m.organization_id = v_org
                              AND m.status <> 'archived'
                            ORDER BY
                                (m.status = 'active') DESC,
                                m.id
                            LIMIT 1
                        ) mapping ON true

                        WHERE v.product_id = p.id
                          AND v.organization_id = v_org
                    ), '[]'::jsonb)
                )
                ORDER BY c.name
            )
            FROM public.commerce_products p

            JOIN public.catalog_items c
              ON c.id = p.catalog_item_id
              AND c.organization_id = v_org

            JOIN public.commerce_storefronts s
              ON s.id = p.storefront_id
              AND s.organization_id = v_org

            WHERE p.organization_id = v_org
        ), '[]'::jsonb)
    )
    INTO v_result;

    RETURN v_result;
END;
$$;

CREATE FUNCTION public.commerce_update_draft_price(
    p_slug text,
    p_variant_id uuid,
    p_price_cents bigint
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_org uuid;
BEGIN

    IF p_price_cents IS NULL
       OR p_price_cents NOT BETWEEN 50 AND 99999999
    THEN
        RAISE EXCEPTION 'Invalid retail price'
            USING ERRCODE = '22023';
    END IF;

    SELECT id INTO v_org
    FROM public.organizations
    WHERE slug = p_slug;

    IF v_org IS NULL
       OR NOT coalesce(private.can_manage_catalog(v_org), false)
    THEN
        RAISE EXCEPTION 'Commerce access denied'
            USING ERRCODE = '42501';
    END IF;

    PERFORM 1
    FROM public.organizations
    WHERE id = v_org
    FOR UPDATE;

    UPDATE public.commerce_variants v
    SET price_cents = p_price_cents
    FROM public.commerce_products p
    WHERE v.id = p_variant_id
      AND v.organization_id = v_org
      AND v.product_id = p.id
      AND p.organization_id = v_org
      AND p.status = 'draft'
      AND v.status = 'draft';

    RETURN FOUND;
END;
$$;

REVOKE ALL ON FUNCTION public.commerce_get_dashboard(text)
FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.commerce_update_draft_price(
    text, uuid, bigint
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.commerce_get_dashboard(text)
TO authenticated;

GRANT EXECUTE ON FUNCTION public.commerce_update_draft_price(
    text, uuid, bigint
)
TO authenticated;

COMMIT;
