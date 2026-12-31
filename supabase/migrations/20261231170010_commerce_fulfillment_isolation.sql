BEGIN;

-- HARD-001: Prevent stale-snapshot fulfillment allocation.
-- Fulfillment mutations require READ COMMITTED isolation.

CREATE OR REPLACE FUNCTION private.guard_commerce_fulfillment()
RETURNS trigger
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_item public.commerce_order_items%ROWTYPE;
    v_allocated bigint;
BEGIN
    -- Fail closed before acquiring allocation locks.
    IF pg_catalog.current_setting('transaction_isolation')
        <> 'read committed'
    THEN
        RAISE EXCEPTION
            'Commerce fulfillment requires READ COMMITTED isolation'
            USING ERRCODE = '0A000';
    END IF;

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

COMMENT ON FUNCTION private.guard_commerce_fulfillment()
IS 'Commerce V1 fulfillment integrity guard. INSERT and UPDATE require READ COMMITTED isolation to prevent stale-snapshot over-allocation.';

COMMIT;