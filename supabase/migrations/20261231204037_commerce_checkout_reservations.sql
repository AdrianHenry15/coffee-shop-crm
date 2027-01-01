BEGIN;

ALTER TABLE public.commerce_orders
ADD CONSTRAINT commerce_orders_checkout_identity_key
UNIQUE (
    id,
    organization_id,
    storefront_id,
    currency,
    total_cents
);

CREATE TABLE public.commerce_checkout_reservations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    organization_id uuid NOT NULL,
    storefront_id uuid NOT NULL,
    order_id uuid NOT NULL,

    provider text NOT NULL DEFAULT 'stripe'
        CHECK (provider = 'stripe'),

    environment text NOT NULL DEFAULT 'test'
        CHECK (environment = 'test'),

    provider_account_ref text NOT NULL
        CHECK (
            provider_account_ref ~ '^acct_[a-zA-Z0-9]+$'
            AND length(provider_account_ref) <= 255
        ),

    operation_key uuid NOT NULL DEFAULT gen_random_uuid(),

    currency text NOT NULL DEFAULT 'USD'
        CHECK (currency = 'USD'),

    amount_cents bigint NOT NULL
        CHECK (amount_cents BETWEEN 50 AND 99999999),

    status text NOT NULL DEFAULT 'reserved'
        CHECK (
            status IN (
                'reserved',
                'uncertain',
                'session_created',
                'rejected'
            )
        ),

    provider_session_ref text
        CHECK (
            provider_session_ref ~ '^cs_test_[a-zA-Z0-9_]+$'
            AND length(provider_session_ref) <= 255
        ),

    created_at timestamptz NOT NULL DEFAULT now(),

    retry_until timestamptz NOT NULL
        DEFAULT (now() + interval '20 hours'),

    updated_at timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT commerce_checkout_order_fkey
        FOREIGN KEY (
            order_id,
            organization_id,
            storefront_id,
            currency,
            amount_cents
        )
        REFERENCES public.commerce_orders (
            id,
            organization_id,
            storefront_id,
            currency,
            total_cents
        )
        ON DELETE RESTRICT
        ON UPDATE RESTRICT,

    UNIQUE (id, organization_id),
    UNIQUE (order_id),
    UNIQUE (operation_key),

    UNIQUE (
        provider,
        environment,
        provider_account_ref,
        provider_session_ref
    ),

    CHECK (
        retry_until > created_at
        AND retry_until <= created_at + interval '20 hours'
    ),

    CHECK (
        (status = 'session_created'
            AND provider_session_ref IS NOT NULL)
        OR
        (status <> 'session_created'
            AND provider_session_ref IS NULL)
    )
);

CREATE INDEX commerce_checkout_org_created_idx
ON public.commerce_checkout_reservations (
    organization_id,
    created_at DESC
);

ALTER TABLE public.commerce_checkout_reservations
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.commerce_checkout_reservations
FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION private.guard_commerce_checkout_reservation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Checkout reservations cannot be deleted'
            USING ERRCODE = '23514';
    END IF;

    IF TG_OP = 'INSERT' THEN
        IF NEW.status <> 'reserved'
            OR NEW.provider_session_ref IS NOT NULL
        THEN
            RAISE EXCEPTION 'Checkout must begin reserved'
                USING ERRCODE = '23514';
        END IF;

        NEW.created_at := now();
        NEW.retry_until := NEW.created_at + interval '20 hours';
        NEW.updated_at := NEW.created_at;

        RETURN NEW;
    END IF;

    IF ROW(
        NEW.id,
        NEW.organization_id,
        NEW.storefront_id,
        NEW.order_id,
        NEW.provider,
        NEW.environment,
        NEW.provider_account_ref,
        NEW.operation_key,
        NEW.currency,
        NEW.amount_cents,
        NEW.created_at,
        NEW.retry_until
    ) IS DISTINCT FROM ROW(
        OLD.id,
        OLD.organization_id,
        OLD.storefront_id,
        OLD.order_id,
        OLD.provider,
        OLD.environment,
        OLD.provider_account_ref,
        OLD.operation_key,
        OLD.currency,
        OLD.amount_cents,
        OLD.created_at,
        OLD.retry_until
    ) THEN
        RAISE EXCEPTION 'Checkout reservation identity cannot change'
            USING ERRCODE = '23514';
    END IF;

    IF OLD.status IN ('session_created', 'rejected')
        AND (
            NEW.status IS DISTINCT FROM OLD.status
            OR NEW.provider_session_ref
                IS DISTINCT FROM OLD.provider_session_ref
        )
    THEN
        RAISE EXCEPTION 'Final checkout outcome cannot change'
            USING ERRCODE = '23514';
    END IF;

    IF OLD.status = 'uncertain'
        AND NEW.status NOT IN ('uncertain', 'session_created')
    THEN
        RAISE EXCEPTION 'Uncertain checkout requires reconciliation'
            USING ERRCODE = '23514';
    END IF;

    NEW.updated_at := now();

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION
private.guard_commerce_checkout_reservation()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER guard_commerce_checkout_reservation
BEFORE INSERT OR UPDATE OR DELETE
ON public.commerce_checkout_reservations
FOR EACH ROW
EXECUTE FUNCTION private.guard_commerce_checkout_reservation();

COMMENT ON TABLE public.commerce_checkout_reservations
IS 'Test-only durable Stripe checkout reservations. No direct runtime access.';


CREATE FUNCTION private.reserve_commerce_checkout(
    p_organization_id uuid,
    p_storefront_id uuid,
    p_order_id uuid,
    p_provider_account_ref text
)
RETURNS public.commerce_checkout_reservations
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_order public.commerce_orders%ROWTYPE;
    v_reservation public.commerce_checkout_reservations%ROWTYPE;
    v_subtotal numeric;
    v_item_count bigint;
BEGIN
    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION 'Checkout requires READ COMMITTED isolation'
            USING ERRCODE = '0A000';
    END IF;

    IF p_organization_id IS NULL
        OR p_storefront_id IS NULL
        OR p_order_id IS NULL
        OR p_provider_account_ref IS NULL
        OR p_provider_account_ref !~ '^acct_[a-zA-Z0-9]+$'
        OR length(p_provider_account_ref) > 255
    THEN
        RAISE EXCEPTION 'Invalid checkout request'
            USING ERRCODE = '22023';
    END IF;

    SELECT *
    INTO v_order
    FROM public.commerce_orders
    WHERE id = p_order_id
        AND organization_id = p_organization_id
        AND storefront_id = p_storefront_id
    FOR UPDATE;

    IF NOT FOUND OR v_order.status <> 'draft' THEN
        RAISE EXCEPTION 'Checkout order unavailable'
            USING ERRCODE = '22023';
    END IF;

    SELECT *
    INTO v_reservation
    FROM public.commerce_checkout_reservations
    WHERE order_id = v_order.id;

    IF FOUND THEN
        IF v_reservation.provider_account_ref
            IS DISTINCT FROM p_provider_account_ref
        THEN
            RAISE EXCEPTION 'Checkout merchant mismatch'
                USING ERRCODE = '22023';
        END IF;

        RETURN v_reservation;
    END IF;

    SELECT count(*), coalesce(sum(line_total_cents), 0)
    INTO v_item_count, v_subtotal
    FROM public.commerce_order_items
    WHERE order_id = v_order.id
        AND organization_id = v_order.organization_id;

    IF v_item_count = 0
        OR v_subtotal <> v_order.subtotal_cents
        OR v_order.total_cents NOT BETWEEN 50 AND 99999999
        OR v_order.currency <> 'USD'
        OR EXISTS (
            SELECT 1
            FROM public.commerce_order_items
            WHERE order_id = v_order.id
                AND fulfillment_type <> 'digital'
        )
    THEN
        RAISE EXCEPTION 'Order is not eligible for checkout'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.commerce_checkout_reservations (
        organization_id,
        storefront_id,
        order_id,
        provider_account_ref,
        currency,
        amount_cents
    )
    VALUES (
        v_order.organization_id,
        v_order.storefront_id,
        v_order.id,
        p_provider_account_ref,
        v_order.currency,
        v_order.total_cents
    )
    RETURNING * INTO v_reservation;

    RETURN v_reservation;
END;
$$;

REVOKE ALL ON FUNCTION private.reserve_commerce_checkout(
    uuid, uuid, uuid, text
)
FROM PUBLIC, anon, authenticated, service_role;


CREATE FUNCTION private.claim_commerce_checkout(
    p_organization_id uuid,
    p_reservation_id uuid
)
RETURNS public.commerce_checkout_reservations
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_reservation public.commerce_checkout_reservations%ROWTYPE;
BEGIN
    UPDATE public.commerce_checkout_reservations
    SET status = 'uncertain'
    WHERE id = p_reservation_id
        AND organization_id = p_organization_id
        AND status = 'reserved'
        AND retry_until > clock_timestamp()
    RETURNING * INTO v_reservation;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Checkout cannot be claimed'
            USING ERRCODE = '22023';
    END IF;

    RETURN v_reservation;
END;
$$;

REVOKE ALL ON FUNCTION private.claim_commerce_checkout(
    uuid, uuid
)
FROM PUBLIC, anon, authenticated, service_role;


CREATE FUNCTION private.record_commerce_checkout_session(
    p_organization_id uuid,
    p_reservation_id uuid,
    p_operation_key uuid,
    p_provider_account_ref text,
    p_provider_session_ref text
)
RETURNS public.commerce_checkout_reservations
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_reservation public.commerce_checkout_reservations%ROWTYPE;
BEGIN
    SELECT *
    INTO v_reservation
    FROM public.commerce_checkout_reservations
    WHERE id = p_reservation_id
        AND organization_id = p_organization_id
        AND operation_key = p_operation_key
        AND provider_account_ref = p_provider_account_ref
    FOR UPDATE;

    IF NOT FOUND
        OR p_provider_session_ref IS NULL
        OR p_provider_session_ref !~ '^cs_test_[a-zA-Z0-9_]+$'
        OR length(p_provider_session_ref) > 255
    THEN
        RAISE EXCEPTION 'Invalid checkout outcome'
            USING ERRCODE = '22023';
    END IF;

    IF v_reservation.status = 'session_created'
        AND v_reservation.provider_session_ref = p_provider_session_ref
    THEN
        RETURN v_reservation;
    END IF;

    IF v_reservation.status <> 'uncertain' THEN
        RAISE EXCEPTION 'Checkout outcome cannot be recorded'
            USING ERRCODE = '22023';
    END IF;

    UPDATE public.commerce_checkout_reservations
    SET status = 'session_created',
        provider_session_ref = p_provider_session_ref
    WHERE id = v_reservation.id
    RETURNING * INTO v_reservation;

    RETURN v_reservation;
END;
$$;

REVOKE ALL ON FUNCTION private.record_commerce_checkout_session(
    uuid, uuid, uuid, text, text
)
FROM PUBLIC, anon, authenticated, service_role;


CREATE FUNCTION private.guard_reserved_commerce_order()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION 'Commerce order updates require READ COMMITTED'
            USING ERRCODE = '0A000';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.commerce_checkout_reservations
        WHERE order_id = OLD.id
    ) AND ROW(
        NEW.status,
        NEW.customer_email,
        NEW.customer_name,
        NEW.subtotal_cents,
        NEW.shipping_cents,
        NEW.tax_cents,
        NEW.discount_cents,
        NEW.total_cents,
        NEW.currency
    ) IS DISTINCT FROM ROW(
        OLD.status,
        OLD.customer_email,
        OLD.customer_name,
        OLD.subtotal_cents,
        OLD.shipping_cents,
        OLD.tax_cents,
        OLD.discount_cents,
        OLD.total_cents,
        OLD.currency
    ) THEN
        RAISE EXCEPTION 'Reserved commerce order cannot change'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_reserved_commerce_order()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER guard_reserved_commerce_order
BEFORE UPDATE ON public.commerce_orders
FOR EACH ROW
EXECUTE FUNCTION private.guard_reserved_commerce_order();


CREATE FUNCTION private.guard_reserved_commerce_order_item()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION 'Commerce item insertion requires READ COMMITTED'
            USING ERRCODE = '0A000';
    END IF;

    PERFORM 1
    FROM public.commerce_orders
    WHERE id = NEW.order_id
        AND organization_id = NEW.organization_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Commerce order unavailable'
            USING ERRCODE = '23503';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.commerce_checkout_reservations
        WHERE order_id = NEW.order_id
    ) THEN
        RAISE EXCEPTION 'Reserved order cannot receive additional items'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.guard_reserved_commerce_order_item()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER guard_reserved_commerce_order_item
BEFORE INSERT ON public.commerce_order_items
FOR EACH ROW
EXECUTE FUNCTION private.guard_reserved_commerce_order_item();

COMMIT;
