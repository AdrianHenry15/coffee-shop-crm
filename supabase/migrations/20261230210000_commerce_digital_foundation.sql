BEGIN;

-- No organization receives additional storage automatically.
CREATE TABLE public.commerce_storage_allocations (
    organization_id uuid PRIMARY KEY
        REFERENCES public.organizations(id) ON DELETE RESTRICT,

    max_bytes bigint NOT NULL DEFAULT 0
        CHECK (
            max_bytes BETWEEN 0 AND 9007199254740991
        ),

    enabled boolean NOT NULL DEFAULT false,

    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.commerce_digital_assets (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL
        REFERENCES public.organizations(id) ON DELETE RESTRICT,

    asset_key uuid NOT NULL DEFAULT gen_random_uuid(),

    version_number integer NOT NULL DEFAULT 1
        CHECK (version_number > 0),

    file_name text NOT NULL
        CHECK (
            length(btrim(file_name)) BETWEEN 1 AND 255
            AND file_name !~ '[/\\]'
        ),

    content_type text NOT NULL
        CHECK (
            length(btrim(content_type)) BETWEEN 1 AND 150
        ),

    size_bytes bigint NOT NULL
        CHECK (
            size_bytes BETWEEN 1 AND 9007199254740991
        ),

    sha256 text NOT NULL
        CHECK (sha256 ~ '^[a-f0-9]{64}$'),

    bucket_id text NOT NULL DEFAULT 'commerce-assets'
        CHECK (bucket_id = 'commerce-assets'),

    object_path text GENERATED ALWAYS AS (
        organization_id::text || '/' ||
        asset_key::text || '/' ||
        version_number::text || '/' ||
        id::text
    ) STORED,

    status text NOT NULL DEFAULT 'draft'
        CHECK (
            status IN (
                'draft',
                'reserved',
                'ready',
                'retired',
                'quarantined'
            )
        ),

    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),

    UNIQUE (id, organization_id),

    UNIQUE (
        organization_id,
        asset_key,
        version_number
    ),

    UNIQUE (bucket_id, object_path)
);

CREATE TABLE public.commerce_variant_assets (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL,
    variant_id uuid NOT NULL,
    asset_id uuid NOT NULL,

    created_at timestamptz NOT NULL DEFAULT now(),

    FOREIGN KEY (variant_id, organization_id)
        REFERENCES public.commerce_variants(id, organization_id)
        ON DELETE CASCADE,

    FOREIGN KEY (asset_id, organization_id)
        REFERENCES public.commerce_digital_assets(id, organization_id)
        ON DELETE RESTRICT,

    UNIQUE (id, organization_id),
    UNIQUE (variant_id, asset_id)
);

CREATE TABLE public.commerce_entitlements (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL,
    order_item_id uuid NOT NULL,
    asset_id uuid NOT NULL,

    status text NOT NULL DEFAULT 'pending'
        CHECK (
            status IN (
                'pending',
                'active',
                'revoked',
                'expired'
            )
        ),

    activated_at timestamptz,
    revoked_at timestamptz,
    expires_at timestamptz,

    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),

    FOREIGN KEY (order_item_id, organization_id)
        REFERENCES public.commerce_order_items(id, organization_id)
        ON DELETE RESTRICT,

    FOREIGN KEY (asset_id, organization_id)
        REFERENCES public.commerce_digital_assets(id, organization_id)
        ON DELETE RESTRICT,

    UNIQUE (id, organization_id),
    UNIQUE (order_item_id, asset_id),

    CHECK (
        status <> 'active'
        OR (
            activated_at IS NOT NULL
            AND revoked_at IS NULL
        )
    ),

    CHECK (
        status <> 'revoked'
        OR revoked_at IS NOT NULL
    ),

    CHECK (
        expires_at IS NULL
        OR activated_at IS NULL
        OR expires_at > activated_at
    )
);

CREATE INDEX commerce_digital_assets_org_idx
    ON public.commerce_digital_assets(
        organization_id, status
    );

CREATE INDEX commerce_variant_assets_asset_idx
    ON public.commerce_variant_assets(
        asset_id, organization_id
    );

CREATE INDEX commerce_entitlements_item_idx
    ON public.commerce_entitlements(
        order_item_id, organization_id
    );

CREATE INDEX commerce_entitlements_asset_idx
    ON public.commerce_entitlements(
        asset_id, organization_id
    );

-- Metadata-only stage. Uploads and ready assets are
-- deliberately disabled until storage enforcement exists.
CREATE FUNCTION private.guard_commerce_digital_asset()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.id IS DISTINCT FROM OLD.id
            OR NEW.organization_id IS DISTINCT FROM OLD.organization_id
            OR NEW.asset_key IS DISTINCT FROM OLD.asset_key
            OR NEW.version_number IS DISTINCT FROM OLD.version_number
            OR NEW.file_name IS DISTINCT FROM OLD.file_name
            OR NEW.content_type IS DISTINCT FROM OLD.content_type
            OR NEW.size_bytes IS DISTINCT FROM OLD.size_bytes
            OR NEW.sha256 IS DISTINCT FROM OLD.sha256
            OR NEW.bucket_id IS DISTINCT FROM OLD.bucket_id
        THEN
            RAISE EXCEPTION 'Digital asset version is immutable'
                USING ERRCODE = '23514';
        END IF;

        NEW.created_at := OLD.created_at;
        NEW.updated_at := now();
    END IF;

    IF NEW.status IN ('reserved', 'ready') THEN
        RAISE EXCEPTION 'Commerce storage activation is disabled'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_commerce_digital_asset()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER guard_commerce_digital_asset
BEFORE INSERT OR UPDATE ON public.commerce_digital_assets
FOR EACH ROW
EXECUTE FUNCTION private.guard_commerce_digital_asset();

-- Only digital variants may reference downloadable assets.
CREATE FUNCTION private.guard_commerce_variant_asset()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
    v_type text;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        RAISE EXCEPTION 'Asset mappings cannot be rewritten'
            USING ERRCODE = '23514';
    END IF;

    SELECT fulfillment_type
    INTO v_type
    FROM public.commerce_variants
    WHERE id = NEW.variant_id
        AND organization_id = NEW.organization_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Commerce variant unavailable'
            USING ERRCODE = '23503';
    END IF;

    IF v_type <> 'digital' THEN
        RAISE EXCEPTION 'Only digital variants support downloadable assets'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_commerce_variant_asset()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER guard_commerce_variant_asset
BEFORE INSERT OR UPDATE ON public.commerce_variant_assets
FOR EACH ROW
EXECUTE FUNCTION private.guard_commerce_variant_asset();

-- Entitlements remain inactive until verified-payment
-- and immutable purchase-asset snapshot logic exists.
CREATE FUNCTION private.guard_commerce_entitlement()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
    v_item public.commerce_order_items%ROWTYPE;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.id IS DISTINCT FROM OLD.id
            OR NEW.organization_id IS DISTINCT FROM OLD.organization_id
            OR NEW.order_item_id IS DISTINCT FROM OLD.order_item_id
            OR NEW.asset_id IS DISTINCT FROM OLD.asset_id
        THEN
            RAISE EXCEPTION 'Entitlement identity cannot change'
                USING ERRCODE = '23514';
        END IF;

        NEW.created_at := OLD.created_at;
        NEW.updated_at := now();
    END IF;

    SELECT *
    INTO v_item
    FROM public.commerce_order_items
    WHERE id = NEW.order_item_id
        AND organization_id = NEW.organization_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Commerce order item unavailable'
            USING ERRCODE = '23503';
    END IF;

    IF v_item.fulfillment_type <> 'digital' THEN
        RAISE EXCEPTION 'Digital entitlement requires a digital purchase'
            USING ERRCODE = '23514';
    END IF;

    IF NEW.status = 'active'
        OR NEW.activated_at IS NOT NULL
    THEN
        RAISE EXCEPTION 'Commerce entitlement activation is disabled'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_commerce_entitlement()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER guard_commerce_entitlement
BEFORE INSERT OR UPDATE ON public.commerce_entitlements
FOR EACH ROW
EXECUTE FUNCTION private.guard_commerce_entitlement();

-- Fail closed until dedicated authorization functions exist.
DO $$
DECLARE
    v_table text;
BEGIN
    FOREACH v_table IN ARRAY ARRAY[
        'commerce_storage_allocations',
        'commerce_digital_assets',
        'commerce_variant_assets',
        'commerce_entitlements'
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
    END LOOP;
END;
$$;

COMMIT;
