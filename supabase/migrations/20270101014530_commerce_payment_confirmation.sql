BEGIN;

ALTER TABLE public.commerce_orders
DROP CONSTRAINT commerce_orders_foundation_state_check;

ALTER TABLE public.commerce_orders
ADD CONSTRAINT commerce_orders_foundation_state_check
CHECK (status IN ('draft', 'confirmed', 'cancelled'));

ALTER TABLE public.commerce_payments
DROP CONSTRAINT commerce_payments_foundation_state_check;

ALTER TABLE public.commerce_payments
ADD CONSTRAINT commerce_payments_foundation_state_check
CHECK (
    status IN ('pending', 'succeeded', 'failed', 'cancelled')
);

CREATE UNIQUE INDEX commerce_one_successful_payment_per_order
ON public.commerce_payments(order_id)
WHERE status = 'succeeded';

CREATE OR REPLACE FUNCTION private.guard_reserved_commerce_order()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION 'Commerce requires READ COMMITTED'
            USING ERRCODE = '0A000';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.commerce_checkout_reservations
        WHERE order_id = OLD.id
    ) THEN

        IF ROW(
            NEW.customer_email,
            NEW.customer_name,
            NEW.subtotal_cents,
            NEW.shipping_cents,
            NEW.tax_cents,
            NEW.discount_cents,
            NEW.total_cents,
            NEW.currency
        ) IS DISTINCT FROM ROW(
            OLD.customer_email,
            OLD.customer_name,
            OLD.subtotal_cents,
            OLD.shipping_cents,
            OLD.tax_cents,
            OLD.discount_cents,
            OLD.total_cents,
            OLD.currency
        ) THEN
            RAISE EXCEPTION 'Reserved order details cannot change'
                USING ERRCODE = '23514';
        END IF;

        IF NEW.status IS DISTINCT FROM OLD.status THEN
            IF NOT (
                OLD.status = 'draft'
                AND NEW.status = 'confirmed'
                AND EXISTS (
                    SELECT 1
                    FROM public.commerce_payments p
                    JOIN public.commerce_checkout_reservations r
                        ON r.order_id = p.order_id
                        AND r.organization_id = p.organization_id
                        AND r.provider_account_ref = p.provider_account_ref
                    WHERE p.order_id = OLD.id
                        AND p.organization_id = OLD.organization_id
                        AND p.provider = 'stripe'
                        AND p.status = 'succeeded'
                        AND p.amount_cents = OLD.total_cents
                        AND p.currency = OLD.currency
                        AND r.status = 'session_created'
                        AND r.environment = 'test'
                )
            ) THEN
                RAISE EXCEPTION 'Invalid reserved order transition'
                    USING ERRCODE = '23514';
            END IF;
        END IF;
    ELSIF NEW.status = 'confirmed'
        AND OLD.status IS DISTINCT FROM NEW.status
    THEN
        RAISE EXCEPTION 'Verified checkout required'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

CREATE FUNCTION commerce_internal.confirm_stripe_payment(
    p_organization_id uuid,
    p_order_id uuid,
    p_operation_key uuid,
    p_account_ref text,
    p_session_ref text,
    p_payment_ref text,
    p_event_ref text,
    p_payload_sha256 text,
    p_amount_cents bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_order public.commerce_orders%ROWTYPE;
    v_res public.commerce_checkout_reservations%ROWTYPE;
    v_payment public.commerce_payments%ROWTYPE;
    v_event public.commerce_provider_events%ROWTYPE;
BEGIN
    IF current_setting('role', true)
        IS DISTINCT FROM 'service_role'
        OR auth.uid() IS NOT NULL
    THEN
        RAISE EXCEPTION 'Payment authorization required'
            USING ERRCODE = '42501';
    END IF;

    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION 'Commerce requires READ COMMITTED'
            USING ERRCODE = '0A000';
    END IF;

    IF p_account_ref IS NULL
        OR p_account_ref !~ '^acct_[a-zA-Z0-9]+$'
        OR p_session_ref IS NULL
        OR p_session_ref !~ '^cs_test_[a-zA-Z0-9_]+$'
        OR p_payment_ref IS NULL
        OR p_payment_ref !~ '^pi_[a-zA-Z0-9]+$'
        OR p_event_ref IS NULL
        OR p_event_ref !~ '^evt_[a-zA-Z0-9]+$'
        OR p_payload_sha256 IS NULL
        OR p_payload_sha256 !~ '^[a-f0-9]{64}$'
        OR p_amount_cents IS NULL
        OR p_amount_cents NOT BETWEEN 50 AND 99999999
    THEN
        RAISE EXCEPTION 'Invalid payment confirmation'
            USING ERRCODE = '22023';
    END IF;

    SELECT *
    INTO v_order
    FROM public.commerce_orders
    WHERE id = p_order_id
        AND organization_id = p_organization_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Commerce order unavailable'
            USING ERRCODE = '22023';
    END IF;

    SELECT *
    INTO v_res
    FROM public.commerce_checkout_reservations
    WHERE order_id = p_order_id
        AND organization_id = p_organization_id
        AND storefront_id = v_order.storefront_id
        AND operation_key = p_operation_key
        AND provider_account_ref = p_account_ref
        AND provider_session_ref = p_session_ref
        AND provider = 'stripe'
        AND environment = 'test'
        AND status = 'session_created'
    FOR UPDATE;

    IF NOT FOUND
        OR v_res.amount_cents IS DISTINCT FROM p_amount_cents
        OR v_order.total_cents IS DISTINCT FROM p_amount_cents
        OR v_order.currency <> 'USD'
    THEN
        RAISE EXCEPTION 'Payment does not match checkout'
            USING ERRCODE = '22023';
    END IF;

    SELECT *
    INTO v_event
    FROM public.commerce_provider_events
    WHERE provider = 'stripe'
        AND environment = 'test'
        AND provider_account_ref = p_account_ref
        AND provider_event_ref = p_event_ref;

    IF FOUND THEN
        IF v_event.organization_id <> p_organization_id
            OR v_event.payload_sha256 <> p_payload_sha256
        THEN
            RAISE EXCEPTION 'Provider event identity mismatch'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    SELECT *
    INTO v_payment
    FROM public.commerce_payments
    WHERE order_id = p_order_id
        AND status = 'succeeded';

    IF FOUND THEN
        IF v_payment.provider <> 'stripe'
            OR v_payment.organization_id <> p_organization_id
            OR v_payment.provider_account_ref <> p_account_ref
            OR v_payment.provider_payment_ref <> p_payment_ref
            OR v_payment.amount_cents <> p_amount_cents
            OR v_payment.currency <> 'USD'
            OR v_order.status <> 'confirmed'
        THEN
            RAISE EXCEPTION 'Existing payment mismatch'
                USING ERRCODE = '23514';
        END IF;

        INSERT INTO public.commerce_provider_events (
            organization_id, provider, provider_account_ref,
            provider_event_ref, event_type, payload_sha256,
            environment, status
        )
        VALUES (
            p_organization_id, 'stripe', p_account_ref,
            p_event_ref, 'checkout.session.completed',
            p_payload_sha256, 'test', 'received'
        )
        ON CONFLICT (
            provider, environment,
            provider_account_ref, provider_event_ref
        ) DO NOTHING;

        RETURN jsonb_build_object(
            'status', 'existing',
            'orderId', p_order_id
        );
    END IF;

    IF v_event.id IS NOT NULL OR v_order.status <> 'draft' THEN
        RAISE EXCEPTION 'Order requires reconciliation'
            USING ERRCODE = '23514';
    END IF;

    INSERT INTO public.commerce_provider_events (
        organization_id, provider, provider_account_ref,
        provider_event_ref, event_type, payload_sha256,
        environment, status
    )
    VALUES (
        p_organization_id, 'stripe', p_account_ref,
        p_event_ref, 'checkout.session.completed',
        p_payload_sha256, 'test', 'received'
    );

    INSERT INTO public.commerce_payments (
        organization_id, order_id, provider,
        provider_account_ref, provider_payment_ref,
        status, amount_cents, currency
    )
    VALUES (
        p_organization_id, p_order_id, 'stripe',
        p_account_ref, p_payment_ref,
        'succeeded', p_amount_cents, 'USD'
    );

    UPDATE public.commerce_orders
    SET status = 'confirmed'
    WHERE id = p_order_id;

    INSERT INTO public.commerce_outbox (
        organization_id,
        order_id,
        operation,
        operation_key,
        payload,
        status
    )
    SELECT
        p_organization_id,
        p_order_id,
        'activate_digital_entitlement',
        item.id,
        jsonb_build_object(
            'order_item_id', item.id,
            'variant_id', item.source_variant_id,
            'environment', 'test'
        ),
        'held'
    FROM public.commerce_order_items item
    WHERE item.order_id = p_order_id
        AND item.organization_id = p_organization_id
        AND item.fulfillment_type = 'digital';

    RETURN jsonb_build_object(
        'status', 'confirmed',
        'orderId', p_order_id
    );
END;
$$;

REVOKE ALL ON FUNCTION
commerce_internal.confirm_stripe_payment(
    uuid, uuid, uuid, text, text, text, text, text, bigint
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
commerce_internal.confirm_stripe_payment(
    uuid, uuid, uuid, text, text, text, text, text, bigint
)
TO service_role;

CREATE FUNCTION public.commerce_confirm_stripe_payment(
    p_organization_id uuid,
    p_order_id uuid,
    p_operation_key uuid,
    p_account_ref text,
    p_session_ref text,
    p_payment_ref text,
    p_event_ref text,
    p_payload_sha256 text,
    p_amount_cents bigint
)
RETURNS jsonb
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
    SELECT commerce_internal.confirm_stripe_payment(
        p_organization_id,
        p_order_id,
        p_operation_key,
        p_account_ref,
        p_session_ref,
        p_payment_ref,
        p_event_ref,
        p_payload_sha256,
        p_amount_cents
    );
$$;

REVOKE ALL ON FUNCTION
public.commerce_confirm_stripe_payment(
    uuid, uuid, uuid, text, text, text, text, text, bigint
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
public.commerce_confirm_stripe_payment(
    uuid, uuid, uuid, text, text, text, text, text, bigint
)
TO service_role;

COMMIT;
