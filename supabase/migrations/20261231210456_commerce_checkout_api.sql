BEGIN;

CREATE FUNCTION public.commerce_prepare_checkout(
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

    v_res := private.reserve_commerce_checkout(
        p_organization_id,
        p_storefront_id,
        v_order_id,
        p_provider_account_ref
    );

    RETURN to_jsonb(v_res);
END;
$$;

CREATE FUNCTION public.commerce_claim_checkout(
    p_organization_id uuid,
    p_storefront_id uuid,
    p_reservation_id uuid,
    p_provider_account_ref text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_res public.commerce_checkout_reservations%ROWTYPE;
BEGIN
    SELECT *
    INTO v_res
    FROM public.commerce_checkout_reservations
    WHERE id = p_reservation_id
        AND organization_id = p_organization_id
        AND storefront_id = p_storefront_id
        AND provider_account_ref = p_provider_account_ref
        AND environment = 'test'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Checkout unavailable'
            USING ERRCODE = '42501';
    END IF;

    v_res := private.claim_commerce_checkout(
        p_organization_id,
        p_reservation_id
    );

    RETURN to_jsonb(v_res);
END;
$$;

CREATE FUNCTION public.commerce_record_checkout_session(
    p_organization_id uuid,
    p_storefront_id uuid,
    p_reservation_id uuid,
    p_operation_key uuid,
    p_provider_account_ref text,
    p_provider_session_ref text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_res public.commerce_checkout_reservations%ROWTYPE;
BEGIN
    SELECT *
    INTO v_res
    FROM public.commerce_checkout_reservations
    WHERE id = p_reservation_id
        AND organization_id = p_organization_id
        AND storefront_id = p_storefront_id
        AND provider_account_ref = p_provider_account_ref
        AND environment = 'test'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Checkout unavailable'
            USING ERRCODE = '42501';
    END IF;

    v_res := private.record_commerce_checkout_session(
        p_organization_id,
        p_reservation_id,
        p_operation_key,
        p_provider_account_ref,
        p_provider_session_ref
    );

    RETURN to_jsonb(v_res);
END;
$$;

REVOKE ALL ON FUNCTION public.commerce_prepare_checkout(
    uuid, uuid, uuid, integer, text, uuid, text
) FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.commerce_claim_checkout(
    uuid, uuid, uuid, text
) FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION public.commerce_record_checkout_session(
    uuid, uuid, uuid, uuid, text, text
) FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.commerce_prepare_checkout(
    uuid, uuid, uuid, integer, text, uuid, text
) TO service_role;

GRANT EXECUTE ON FUNCTION public.commerce_claim_checkout(
    uuid, uuid, uuid, text
) TO service_role;

GRANT EXECUTE ON FUNCTION public.commerce_record_checkout_session(
    uuid, uuid, uuid, uuid, text, text
) TO service_role;

COMMIT;
