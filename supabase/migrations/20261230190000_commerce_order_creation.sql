BEGIN;

CREATE FUNCTION private.create_commerce_draft_order(
    p_organization_id uuid,
    p_storefront_id uuid,
    p_variant_id uuid,
    p_quantity integer,
    p_customer_email text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_order_id uuid := gen_random_uuid();
    v_product record;
    v_total bigint;
BEGIN
    IF p_organization_id IS NULL
        OR p_storefront_id IS NULL
        OR p_variant_id IS NULL
        OR p_quantity IS NULL
        OR p_quantity NOT BETWEEN 1 AND 100
    THEN
        RAISE EXCEPTION 'Invalid commerce order request'
            USING ERRCODE = '22023';
    END IF;

    IF p_customer_email IS NULL
        OR length(btrim(p_customer_email)) > 320
        OR btrim(p_customer_email)
            !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    THEN
        RAISE EXCEPTION 'Invalid customer email'
            USING ERRCODE = '22023';
    END IF;

    -- Serialize tenant operations before reading product state.
    PERFORM 1
    FROM public.organizations
    WHERE id = p_organization_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Commerce organization unavailable'
            USING ERRCODE = '22023';
    END IF;

    SELECT
        c.id AS catalog_item_id,
        c.name AS product_name,
        v.id AS variant_id,
        v.name AS variant_name,
        v.sku,
        v.fulfillment_type,
        v.price_cents,
        v.currency,
        v.attributes
    INTO v_product
    FROM public.commerce_variants AS v
    JOIN public.commerce_products AS p
        ON p.id = v.product_id
        AND p.organization_id = v.organization_id
    JOIN public.commerce_storefronts AS s
        ON s.id = p.storefront_id
        AND s.organization_id = p.organization_id
    JOIN public.catalog_items AS c
        ON c.id = p.catalog_item_id
        AND c.organization_id = p.organization_id
    WHERE v.id = p_variant_id
        AND v.organization_id = p_organization_id
        AND s.id = p_storefront_id
        AND s.status = 'active'
        AND p.status = 'active'
        AND c.status = 'published'
        AND v.status = 'active'
        AND v.availability = 'available'
        AND v.currency = s.currency
    FOR SHARE OF c, s, p, v;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Commerce variant unavailable'
            USING ERRCODE = '22023';
    END IF;

    -- Physical checkout requires shipping and tax integration.
    IF v_product.fulfillment_type <> 'digital' THEN
        RAISE EXCEPTION 'Only digital draft orders are supported'
            USING ERRCODE = '22023';
    END IF;

    IF v_product.price_cents NOT BETWEEN 1 AND 9007199254740
    THEN
        RAISE EXCEPTION 'Invalid commerce unit price'
            USING ERRCODE = '22023';
    END IF;

    v_total := v_product.price_cents * p_quantity::bigint;

    INSERT INTO public.commerce_orders (
        id,
        organization_id,
        storefront_id,
        order_number,
        customer_email,
        status,
        currency,
        subtotal_cents,
        total_cents
    )
    VALUES (
        v_order_id,
        p_organization_id,
        p_storefront_id,
        'ORD-' || v_order_id::text,
        btrim(p_customer_email),
        'draft',
        v_product.currency,
        v_total,
        v_total
    );

    INSERT INTO public.commerce_order_items (
        organization_id,
        order_id,
        source_catalog_item_id,
        source_variant_id,
        product_name,
        variant_name,
        sku,
        fulfillment_type,
        quantity,
        unit_price_cents,
        currency,
        attributes_snapshot
    )
    VALUES (
        p_organization_id,
        v_order_id,
        v_product.catalog_item_id,
        v_product.variant_id,
        v_product.product_name,
        v_product.variant_name,
        v_product.sku,
        v_product.fulfillment_type,
        p_quantity,
        v_product.price_cents,
        v_product.currency,
        v_product.attributes
    );

    RETURN v_order_id;
END;
$$;

-- Database-owner testing only.
-- No application or checkout access is authorized yet.
REVOKE ALL ON FUNCTION private.create_commerce_draft_order(
    uuid, uuid, uuid, integer, text
)
FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
