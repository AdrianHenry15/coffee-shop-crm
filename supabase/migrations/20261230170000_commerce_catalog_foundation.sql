BEGIN;

CREATE TABLE public.commerce_storefronts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL
        REFERENCES public.organizations(id) ON DELETE CASCADE,

    name text NOT NULL
        CHECK (length(btrim(name)) BETWEEN 1 AND 200),

    slug text NOT NULL
        CHECK (
            length(slug) BETWEEN 1 AND 120
            AND slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'
        ),

    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'active', 'archived')),

    currency text NOT NULL DEFAULT 'USD'
        CHECK (currency = 'USD'),

    fulfillment_country text NOT NULL DEFAULT 'US'
        CHECK (fulfillment_country = 'US'),

    merchant_mode text NOT NULL DEFAULT 'unconfigured'
        CHECK (
            merchant_mode IN (
                'unconfigured',
                'platform',
                'connected_account'
            )
        ),

    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),

    UNIQUE (id, organization_id),
    UNIQUE (organization_id, slug)
);

CREATE TABLE public.commerce_products (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL,
    storefront_id uuid NOT NULL,
    catalog_item_id uuid NOT NULL,

    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'active', 'archived')),

    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),

    FOREIGN KEY (storefront_id, organization_id)
        REFERENCES public.commerce_storefronts(id, organization_id)
        ON DELETE CASCADE,

    FOREIGN KEY (catalog_item_id, organization_id)
        REFERENCES public.catalog_items(id, organization_id)
        ON DELETE CASCADE,

    UNIQUE (id, organization_id),
    UNIQUE (storefront_id, catalog_item_id)
);

CREATE TABLE public.commerce_variants (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL,
    product_id uuid NOT NULL,

    sku text NOT NULL
        CHECK (length(btrim(sku)) BETWEEN 1 AND 120),

    name text NOT NULL
        CHECK (length(btrim(name)) BETWEEN 1 AND 200),

    fulfillment_type text NOT NULL
        CHECK (
            fulfillment_type IN (
                'digital',
                'print_on_demand',
                'manual'
            )
        ),

    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'active', 'archived')),

    availability text NOT NULL DEFAULT 'unavailable'
        CHECK (
            availability IN (
                'available',
                'unavailable',
                'out_of_stock'
            )
        ),

    price_cents bigint NOT NULL
        CHECK (price_cents BETWEEN 0 AND 9007199254740991),

    currency text NOT NULL DEFAULT 'USD'
        CHECK (currency = 'USD'),

    attributes jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (
            jsonb_typeof(attributes) = 'object'
            AND octet_length(attributes::text) <= 16384
        ),

    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),

    FOREIGN KEY (product_id, organization_id)
        REFERENCES public.commerce_products(id, organization_id)
        ON DELETE CASCADE,

    UNIQUE (id, organization_id),
    UNIQUE (organization_id, sku)
);

CREATE INDEX commerce_products_catalog_idx
    ON public.commerce_products(
        catalog_item_id, organization_id
    );

CREATE INDEX commerce_products_storefront_idx
    ON public.commerce_products(
        storefront_id, organization_id, status
    );

CREATE INDEX commerce_variants_product_idx
    ON public.commerce_variants(
        product_id, organization_id, status
    );

CREATE FUNCTION private.guard_commerce_identity()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    IF NEW.id IS DISTINCT FROM OLD.id
        OR NEW.organization_id IS DISTINCT FROM OLD.organization_id
    THEN
        RAISE EXCEPTION 'Commerce identity cannot change'
            USING ERRCODE = '23514';
    END IF;

    IF TG_TABLE_NAME = 'commerce_products' THEN
        IF NEW.storefront_id IS DISTINCT FROM OLD.storefront_id
            OR NEW.catalog_item_id IS DISTINCT FROM OLD.catalog_item_id
        THEN
            RAISE EXCEPTION 'Commerce product parent cannot change'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    IF TG_TABLE_NAME = 'commerce_variants' THEN
        IF NEW.product_id IS DISTINCT FROM OLD.product_id THEN
            RAISE EXCEPTION 'Commerce variant parent cannot change'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    NEW.created_at := OLD.created_at;
    NEW.updated_at := now();

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_commerce_identity()
FROM PUBLIC, anon, authenticated, service_role;

DO $$
DECLARE
    v_table text;
BEGIN
    FOREACH v_table IN ARRAY ARRAY[
        'commerce_storefronts',
        'commerce_products',
        'commerce_variants'
    ]
    LOOP
        EXECUTE format(
            'ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY',
            v_table
        );

        EXECUTE format(
            'REVOKE ALL ON public.%I
             FROM PUBLIC, anon, authenticated, service_role',
            v_table
        );

        EXECUTE format(
            'GRANT SELECT ON public.%I TO authenticated',
            v_table
        );

        EXECUTE format(
            'GRANT SELECT, INSERT, UPDATE, DELETE
             ON public.%I TO service_role',
            v_table
        );

        EXECUTE format(
            'CREATE POLICY commerce_manager_read
             ON public.%I FOR SELECT TO authenticated
             USING (
                 (SELECT private.can_manage_catalog(organization_id))
             )',
            v_table
        );

        EXECUTE format(
            'CREATE TRIGGER guard_commerce_identity
             BEFORE UPDATE ON public.%I
             FOR EACH ROW
             EXECUTE FUNCTION private.guard_commerce_identity()',
            v_table
        );
    END LOOP;
END;
$$;

COMMIT;
