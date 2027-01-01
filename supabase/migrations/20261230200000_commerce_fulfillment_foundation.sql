BEGIN;

CREATE TABLE public.commerce_suppliers (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL
        REFERENCES public.organizations(id) ON DELETE RESTRICT,

    provider text NOT NULL
        CHECK (
            provider ~ '^[a-z][a-z0-9_]{0,49}$'
        ),

    name text NOT NULL
        CHECK (length(btrim(name)) BETWEEN 1 AND 200),

    external_account_ref text NOT NULL
        CHECK (
            length(btrim(external_account_ref))
                BETWEEN 1 AND 255
        ),

    status text NOT NULL DEFAULT 'inactive'
        CHECK (status IN ('inactive', 'active', 'archived')),

    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),

    UNIQUE (id, organization_id),

    UNIQUE (
        organization_id,
        provider,
        external_account_ref
    )
);

CREATE TABLE public.commerce_supplier_skus (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL,
    supplier_id uuid NOT NULL,
    variant_id uuid NOT NULL,

    external_product_ref text NOT NULL
        CHECK (
            length(btrim(external_product_ref))
                BETWEEN 1 AND 255
        ),

    external_variant_ref text NOT NULL
        CHECK (
            length(btrim(external_variant_ref))
                BETWEEN 1 AND 255
        ),

    unit_cost_cents bigint
        CHECK (
            unit_cost_cents BETWEEN 0 AND 9007199254740
        ),

    currency text NOT NULL DEFAULT 'USD'
        CHECK (currency = 'USD'),

    status text NOT NULL DEFAULT 'inactive'
        CHECK (status IN ('inactive', 'active', 'archived')),

    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),

    FOREIGN KEY (supplier_id, organization_id)
        REFERENCES public.commerce_suppliers(id, organization_id)
        ON DELETE RESTRICT,

    FOREIGN KEY (variant_id, organization_id)
        REFERENCES public.commerce_variants(id, organization_id)
        ON DELETE CASCADE,

    UNIQUE (id, organization_id),
    UNIQUE (supplier_id, variant_id)
);

CREATE TABLE public.commerce_fulfillments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL,
    order_item_id uuid NOT NULL,
    supplier_id uuid,

    fulfillment_type text NOT NULL
        CHECK (
            fulfillment_type IN (
                'digital',
                'print_on_demand',
                'manual'
            )
        ),

    status text NOT NULL DEFAULT 'pending'
        CHECK (
            status IN (
                'pending',
                'processing',
                'submitted',
                'fulfilled',
                'failed',
                'cancelled'
            )
        ),

    quantity integer NOT NULL
        CHECK (quantity BETWEEN 1 AND 1000),

    external_order_ref text
        CHECK (
            length(btrim(external_order_ref))
                BETWEEN 1 AND 255
        ),

    idempotency_key uuid NOT NULL DEFAULT gen_random_uuid(),

    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),

    FOREIGN KEY (order_item_id, organization_id)
        REFERENCES public.commerce_order_items(id, organization_id)
        ON DELETE RESTRICT,

    FOREIGN KEY (supplier_id, organization_id)
        REFERENCES public.commerce_suppliers(id, organization_id)
        ON DELETE RESTRICT,

    UNIQUE (id, organization_id),
    UNIQUE (idempotency_key),

    CHECK (
        (
            fulfillment_type = 'print_on_demand'
            AND supplier_id IS NOT NULL
        )
        OR (
            fulfillment_type IN ('digital', 'manual')
            AND supplier_id IS NULL
            AND external_order_ref IS NULL
        )
    )
);

CREATE TABLE public.commerce_shipments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL,
    fulfillment_id uuid NOT NULL,

    carrier text
        CHECK (length(carrier) <= 100),

    tracking_number text
        CHECK (length(tracking_number) <= 255),

    status text NOT NULL DEFAULT 'pending'
        CHECK (
            status IN (
                'pending',
                'shipped',
                'in_transit',
                'delivered',
                'exception',
                'returned'
            )
        ),

    shipped_at timestamptz,
    delivered_at timestamptz,

    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),

    FOREIGN KEY (fulfillment_id, organization_id)
        REFERENCES public.commerce_fulfillments(id, organization_id)
        ON DELETE RESTRICT,

    UNIQUE (id, organization_id),

    CHECK (
        delivered_at IS NULL
        OR (
            shipped_at IS NOT NULL
            AND delivered_at >= shipped_at
        )
    )
);

CREATE INDEX commerce_supplier_skus_variant_idx
    ON public.commerce_supplier_skus(
        variant_id, organization_id
    );

CREATE INDEX commerce_fulfillments_item_idx
    ON public.commerce_fulfillments(
        order_item_id, organization_id
    );

CREATE INDEX commerce_fulfillments_supplier_idx
    ON public.commerce_fulfillments(
        supplier_id, external_order_ref
    );

CREATE INDEX commerce_shipments_fulfillment_idx
    ON public.commerce_shipments(
        fulfillment_id, organization_id
    );

-- Validate fulfillment identity, type and allocated quantity.
CREATE FUNCTION private.guard_commerce_fulfillment()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
    v_item public.commerce_order_items%ROWTYPE;
    v_allocated bigint;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.id IS DISTINCT FROM OLD.id
            OR NEW.organization_id IS DISTINCT FROM OLD.organization_id
            OR NEW.order_item_id IS DISTINCT FROM OLD.order_item_id
            OR NEW.fulfillment_type IS DISTINCT FROM OLD.fulfillment_type
            OR NEW.supplier_id IS DISTINCT FROM OLD.supplier_id
            OR NEW.idempotency_key IS DISTINCT FROM OLD.idempotency_key
            OR NEW.quantity IS DISTINCT FROM OLD.quantity
        THEN
            RAISE EXCEPTION 'Fulfillment identity cannot change'
                USING ERRCODE = '23514';
        END IF;

        NEW.created_at := OLD.created_at;
        NEW.updated_at := now();
    END IF;

    SELECT *
    INTO v_item
    FROM public.commerce_order_items
    WHERE id = NEW.order_item_id
        AND organization_id = NEW.organization_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order item unavailable'
            USING ERRCODE = '23503';
    END IF;

    IF NEW.fulfillment_type <> v_item.fulfillment_type THEN
        RAISE EXCEPTION 'Fulfillment type does not match purchase'
            USING ERRCODE = '23514';
    END IF;

    SELECT coalesce(sum(quantity), 0)
    INTO v_allocated
    FROM public.commerce_fulfillments
    WHERE order_item_id = NEW.order_item_id
        AND organization_id = NEW.organization_id
        AND id <> NEW.id
        AND status <> 'cancelled';

    IF NEW.status <> 'cancelled'
        AND v_allocated + NEW.quantity > v_item.quantity
    THEN
        RAISE EXCEPTION 'Fulfillment exceeds purchased quantity'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_commerce_fulfillment()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER guard_commerce_fulfillment
BEFORE INSERT OR UPDATE ON public.commerce_fulfillments
FOR EACH ROW
EXECUTE FUNCTION private.guard_commerce_fulfillment();

-- Physical shipments cannot reference digital fulfillment.
CREATE FUNCTION private.guard_commerce_shipment()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
    v_type text;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.id IS DISTINCT FROM OLD.id
            OR NEW.organization_id IS DISTINCT FROM OLD.organization_id
            OR NEW.fulfillment_id IS DISTINCT FROM OLD.fulfillment_id
        THEN
            RAISE EXCEPTION 'Shipment identity cannot change'
                USING ERRCODE = '23514';
        END IF;

        NEW.created_at := OLD.created_at;
        NEW.updated_at := now();
    END IF;

    SELECT fulfillment_type
    INTO v_type
    FROM public.commerce_fulfillments
    WHERE id = NEW.fulfillment_id
        AND organization_id = NEW.organization_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Fulfillment unavailable'
            USING ERRCODE = '23503';
    END IF;

    IF v_type = 'digital' THEN
        RAISE EXCEPTION 'Digital purchases cannot be shipped'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_commerce_shipment()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER guard_commerce_shipment
BEFORE INSERT OR UPDATE ON public.commerce_shipments
FOR EACH ROW
EXECUTE FUNCTION private.guard_commerce_shipment();

-- No runtime access until verified payment and
-- fulfillment authorization functions are implemented.
DO $$
DECLARE
    v_table text;
BEGIN
    FOREACH v_table IN ARRAY ARRAY[
        'commerce_suppliers',
        'commerce_supplier_skus',
        'commerce_fulfillments',
        'commerce_shipments'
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
