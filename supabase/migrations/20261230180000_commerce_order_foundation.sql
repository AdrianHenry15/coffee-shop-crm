BEGIN;

-- Retail orders remain independent of CRM customer capacity.
CREATE TABLE public.commerce_orders (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL,
    storefront_id uuid NOT NULL,

    order_number text NOT NULL
        CHECK (length(btrim(order_number)) BETWEEN 1 AND 100),

    customer_email text NOT NULL
        CHECK (length(btrim(customer_email)) BETWEEN 3 AND 320),

    customer_name text
        CHECK (length(customer_name) <= 200),

    status text NOT NULL DEFAULT 'draft'
        CHECK (
            status IN (
                'draft',
                'pending',
                'confirmed',
                'completed',
                'cancelled'
            )
        ),

    currency text NOT NULL DEFAULT 'USD'
        CHECK (currency = 'USD'),

    subtotal_cents bigint NOT NULL DEFAULT 0,
    shipping_cents bigint NOT NULL DEFAULT 0,
    tax_cents bigint NOT NULL DEFAULT 0,
    discount_cents bigint NOT NULL DEFAULT 0,
    total_cents bigint NOT NULL DEFAULT 0,

    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),

    FOREIGN KEY (storefront_id, organization_id)
        REFERENCES public.commerce_storefronts(id, organization_id)
        ON DELETE RESTRICT,

    UNIQUE (id, organization_id),
    UNIQUE (storefront_id, order_number),

    CHECK (
        subtotal_cents BETWEEN 0 AND 9007199254740991
        AND shipping_cents BETWEEN 0 AND 9007199254740991
        AND tax_cents BETWEEN 0 AND 9007199254740991
        AND discount_cents BETWEEN 0 AND subtotal_cents
        AND total_cents BETWEEN 0 AND 9007199254740991
    ),

    CHECK (
        total_cents =
            subtotal_cents + shipping_cents
            + tax_cents - discount_cents
    )
);

-- Historical snapshots deliberately survive catalog deletion.
CREATE TABLE public.commerce_order_items (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL,
    order_id uuid NOT NULL,

    source_catalog_item_id uuid NOT NULL,
    source_variant_id uuid NOT NULL,

    product_name text NOT NULL
        CHECK (length(btrim(product_name)) BETWEEN 1 AND 200),

    variant_name text NOT NULL
        CHECK (length(btrim(variant_name)) BETWEEN 1 AND 200),

    sku text NOT NULL
        CHECK (length(btrim(sku)) BETWEEN 1 AND 120),

    fulfillment_type text NOT NULL
        CHECK (
            fulfillment_type IN (
                'digital',
                'print_on_demand',
                'manual'
            )
        ),

    quantity integer NOT NULL
        CHECK (quantity BETWEEN 1 AND 1000),

    unit_price_cents bigint NOT NULL
        CHECK (
            unit_price_cents BETWEEN 0 AND 9007199254740
        ),

    line_total_cents bigint GENERATED ALWAYS AS (
        quantity::bigint * unit_price_cents
    ) STORED,

    currency text NOT NULL DEFAULT 'USD'
        CHECK (currency = 'USD'),

    attributes_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (
            jsonb_typeof(attributes_snapshot) = 'object'
            AND octet_length(attributes_snapshot::text) <= 16384
        ),

    created_at timestamptz NOT NULL DEFAULT now(),

    FOREIGN KEY (order_id, organization_id)
        REFERENCES public.commerce_orders(id, organization_id)
        ON DELETE RESTRICT,

    UNIQUE (id, organization_id)
);

-- Payment records are separate from SaaS subscription billing.
CREATE TABLE public.commerce_payments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id uuid NOT NULL,
    order_id uuid NOT NULL,

    provider text NOT NULL
        CHECK (provider IN ('stripe', 'test')),

    provider_account_ref text NOT NULL
        CHECK (length(btrim(provider_account_ref)) BETWEEN 1 AND 255),

    provider_payment_ref text NOT NULL
        CHECK (length(btrim(provider_payment_ref)) BETWEEN 1 AND 255),

    status text NOT NULL DEFAULT 'pending'
        CHECK (
            status IN (
                'pending',
                'processing',
                'succeeded',
                'failed',
                'cancelled',
                'partially_refunded',
                'refunded'
            )
        ),

    amount_cents bigint NOT NULL
        CHECK (amount_cents BETWEEN 0 AND 9007199254740991),

    currency text NOT NULL DEFAULT 'USD'
        CHECK (currency = 'USD'),

    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),

    FOREIGN KEY (order_id, organization_id)
        REFERENCES public.commerce_orders(id, organization_id)
        ON DELETE RESTRICT,

    UNIQUE (id, organization_id),

    UNIQUE (
        provider,
        provider_account_ref,
        provider_payment_ref
    )
);

CREATE INDEX commerce_orders_org_created_idx
    ON public.commerce_orders(
        organization_id, created_at DESC
    );

CREATE INDEX commerce_order_items_order_idx
    ON public.commerce_order_items(
        order_id, organization_id
    );

CREATE INDEX commerce_payments_order_idx
    ON public.commerce_payments(
        order_id, organization_id
    );

-- Purchase snapshots cannot be edited or deleted.
CREATE FUNCTION private.guard_commerce_order_item_snapshot()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    RAISE EXCEPTION 'Commerce purchase snapshots are immutable'
        USING ERRCODE = '23514';
END;
$$;

REVOKE ALL ON FUNCTION
    private.guard_commerce_order_item_snapshot()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER guard_commerce_order_item_snapshot
BEFORE UPDATE OR DELETE
ON public.commerce_order_items
FOR EACH ROW
EXECUTE FUNCTION private.guard_commerce_order_item_snapshot();

-- Prevent order and payment identity reassignment.
CREATE FUNCTION private.guard_commerce_transaction_identity()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    IF NEW.id IS DISTINCT FROM OLD.id
        OR NEW.organization_id IS DISTINCT FROM OLD.organization_id
    THEN
        RAISE EXCEPTION 'Commerce transaction identity cannot change'
            USING ERRCODE = '23514';
    END IF;

    IF TG_TABLE_NAME = 'commerce_orders' THEN
        IF NEW.storefront_id IS DISTINCT FROM OLD.storefront_id
            OR NEW.order_number IS DISTINCT FROM OLD.order_number
        THEN
            RAISE EXCEPTION 'Commerce order identity cannot change'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    IF TG_TABLE_NAME = 'commerce_payments' THEN
        IF NEW.order_id IS DISTINCT FROM OLD.order_id
            OR NEW.provider IS DISTINCT FROM OLD.provider
            OR NEW.provider_account_ref IS DISTINCT FROM OLD.provider_account_ref
            OR NEW.provider_payment_ref IS DISTINCT FROM OLD.provider_payment_ref
            OR NEW.amount_cents IS DISTINCT FROM OLD.amount_cents
            OR NEW.currency IS DISTINCT FROM OLD.currency
        THEN
            RAISE EXCEPTION 'Commerce payment identity cannot change'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    NEW.created_at := OLD.created_at;
    NEW.updated_at := now();

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION
    private.guard_commerce_transaction_identity()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER guard_commerce_order_identity
BEFORE UPDATE ON public.commerce_orders
FOR EACH ROW
EXECUTE FUNCTION private.guard_commerce_transaction_identity();

CREATE TRIGGER guard_commerce_payment_identity
BEFORE UPDATE ON public.commerce_payments
FOR EACH ROW
EXECUTE FUNCTION private.guard_commerce_transaction_identity();

-- Fail closed: no client access or runtime writes until
-- dedicated transaction authorization functions exist.
DO $$
DECLARE
    v_table text;
BEGIN
    FOREACH v_table IN ARRAY ARRAY[
        'commerce_orders',
        'commerce_order_items',
        'commerce_payments'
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
