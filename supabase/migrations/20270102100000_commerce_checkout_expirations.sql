BEGIN;

CREATE TABLE private.commerce_checkout_expirations (
    order_id uuid PRIMARY KEY,
    organization_id uuid NOT NULL,
    provider_event_id uuid NOT NULL UNIQUE REFERENCES public.commerce_provider_events(id),
    FOREIGN KEY (order_id, organization_id)
        REFERENCES public.commerce_orders(id, organization_id)
);
ALTER TABLE private.commerce_checkout_expirations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.commerce_checkout_expirations FROM PUBLIC, anon, authenticated, service_role;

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
                OR (
                    OLD.status = 'draft'
                    AND NEW.status = 'cancelled'
                    AND EXISTS (
                        SELECT 1 FROM private.commerce_checkout_expirations
                        WHERE order_id = OLD.id AND organization_id = OLD.organization_id
                    )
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

CREATE FUNCTION public.commerce_expire_stripe_checkout(
    p_organization_id uuid,
    p_order_id uuid,
    p_operation_key uuid,
    p_account_ref text,
    p_session_ref text,
    p_event_ref text,
    p_payload_sha256 text,
    p_amount_cents bigint
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    checkout_order public.commerce_orders;
    event_id uuid;
BEGIN
    IF current_setting('role', true) IS DISTINCT FROM 'service_role' OR auth.uid() IS NOT NULL THEN
        RAISE EXCEPTION 'Payment authorization required' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO checkout_order FROM public.commerce_orders
    WHERE id = p_order_id AND organization_id = p_organization_id
    FOR UPDATE;

    IF NOT FOUND OR checkout_order.total_cents IS DISTINCT FROM p_amount_cents
        OR checkout_order.currency <> 'USD' THEN
        RAISE EXCEPTION 'Order does not match expired checkout';
    END IF;

    PERFORM 1 FROM public.commerce_checkout_reservations
    WHERE organization_id = p_organization_id AND order_id = p_order_id
        AND storefront_id = checkout_order.storefront_id AND operation_key = p_operation_key
        AND provider_account_ref = p_account_ref AND provider_session_ref = p_session_ref
        AND provider = 'stripe' AND environment = 'test' AND status = 'session_created'
        AND amount_cents = p_amount_cents AND currency = 'USD'
    FOR UPDATE;

    IF NOT FOUND THEN RAISE EXCEPTION 'Reservation does not match expired checkout'; END IF;

    IF checkout_order.status = 'cancelled' AND EXISTS (
        SELECT 1 FROM private.commerce_checkout_expirations x
        JOIN public.commerce_provider_events e ON e.id = x.provider_event_id
        WHERE x.order_id = p_order_id AND x.organization_id = p_organization_id
            AND e.provider_event_ref = p_event_ref AND e.payload_sha256 = p_payload_sha256
    ) THEN
        RETURN jsonb_build_object('status', 'existing');
    END IF;

    IF checkout_order.status <> 'draft' OR EXISTS (
        SELECT 1 FROM public.commerce_payments
        WHERE organization_id = p_organization_id AND order_id = p_order_id AND status = 'succeeded'
    ) THEN
        RAISE EXCEPTION 'Order requires reconciliation';
    END IF;

    INSERT INTO public.commerce_provider_events (
        organization_id, provider, provider_account_ref, provider_event_ref,
        event_type, payload_sha256, environment, status
    ) VALUES (
        p_organization_id, 'stripe', p_account_ref, p_event_ref,
        'checkout.session.expired', p_payload_sha256, 'test', 'received'
    ) RETURNING id INTO event_id;

    INSERT INTO private.commerce_checkout_expirations VALUES (p_order_id, p_organization_id, event_id);
    UPDATE public.commerce_orders SET status = 'cancelled'
    WHERE id = p_order_id AND organization_id = p_organization_id;
    RETURN jsonb_build_object('status', 'cancelled');
END;
$$;

REVOKE ALL ON FUNCTION public.commerce_expire_stripe_checkout(uuid,uuid,uuid,text,text,text,text,bigint)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.commerce_expire_stripe_checkout(uuid,uuid,uuid,text,text,text,text,bigint)
TO service_role;

CREATE OR REPLACE FUNCTION public.commerce_prepare_checkout(
    p_organization_id uuid,
    p_storefront_id uuid,
    p_variant_id uuid,
    p_quantity integer,
    p_customer_email text,
    p_idempotency_key uuid,
    p_provider_account_ref text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_order_id uuid;
    v_res public.commerce_checkout_reservations%ROWTYPE;
BEGIN
    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION 'Checkout requires READ COMMITTED'
            USING ERRCODE = '0A000';
    END IF;

    v_order_id := private.create_commerce_draft_order_once(
        p_organization_id,
        p_storefront_id,
        p_variant_id,
        p_quantity,
        p_customer_email,
        p_idempotency_key
    );

    SELECT * INTO v_res FROM public.commerce_checkout_reservations
    WHERE order_id = v_order_id AND organization_id = p_organization_id
        AND storefront_id = p_storefront_id AND provider_account_ref = p_provider_account_ref;

    IF FOUND THEN
        IF EXISTS (
            SELECT 1 FROM private.commerce_checkout_expirations
            WHERE order_id = v_order_id AND organization_id = p_organization_id
        ) THEN
            RETURN to_jsonb(v_res) || jsonb_build_object('status', 'rejected', 'provider_session_ref', NULL);
        END IF;
        RETURN to_jsonb(v_res);
    END IF;

    v_res := private.reserve_commerce_checkout(
        p_organization_id,
        p_storefront_id,
        v_order_id,
        p_provider_account_ref
    );

    RETURN to_jsonb(v_res);
END;
$$;

COMMIT;
