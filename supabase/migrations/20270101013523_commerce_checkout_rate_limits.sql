BEGIN;

CREATE SCHEMA commerce_internal;

REVOKE ALL ON SCHEMA commerce_internal
FROM PUBLIC, anon, authenticated, service_role;

GRANT USAGE ON SCHEMA commerce_internal
TO service_role;

CREATE TABLE commerce_internal.checkout_rate_limits (
    storefront_id uuid PRIMARY KEY,
    organization_id uuid NOT NULL,

    minute_start timestamptz NOT NULL,
    minute_count integer NOT NULL
        CHECK (minute_count BETWEEN 1 AND 10),

    hour_start timestamptz NOT NULL,
    hour_count integer NOT NULL
        CHECK (hour_count BETWEEN 1 AND 100),

    CONSTRAINT checkout_rate_storefront_fkey
        FOREIGN KEY (storefront_id, organization_id)
        REFERENCES public.commerce_storefronts(id, organization_id)
        ON DELETE CASCADE
);

ALTER TABLE commerce_internal.checkout_rate_limits
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE commerce_internal.checkout_rate_limits
FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION commerce_internal.consume_checkout_attempt(
    p_organization_id uuid,
    p_storefront_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_now timestamptz;
    v_minute timestamptz;
    v_hour timestamptz;
    v_allowed boolean;
BEGIN
    IF current_setting('role', true)
        IS DISTINCT FROM 'service_role'
        OR auth.uid() IS NOT NULL
    THEN
        RAISE EXCEPTION 'Checkout authorization required'
            USING ERRCODE = '42501';
    END IF;

    IF current_setting('transaction_isolation')
        <> 'read committed'
    THEN
        RAISE EXCEPTION 'Checkout requires READ COMMITTED'
            USING ERRCODE = '0A000';
    END IF;

    PERFORM 1
    FROM public.commerce_storefronts
    WHERE id = p_storefront_id
        AND organization_id = p_organization_id
        AND status = 'active'
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN false;
    END IF;

    v_now := clock_timestamp();
    v_minute := date_trunc('minute', v_now, 'UTC');
    v_hour := date_trunc('hour', v_now, 'UTC');

    INSERT INTO commerce_internal.checkout_rate_limits AS bucket (
        storefront_id,
        organization_id,
        minute_start,
        minute_count,
        hour_start,
        hour_count
    )
    VALUES (
        p_storefront_id,
        p_organization_id,
        v_minute,
        1,
        v_hour,
        1
    )
    ON CONFLICT (storefront_id)
    DO UPDATE SET
        minute_start = v_minute,
        minute_count = CASE
            WHEN bucket.minute_start < v_minute THEN 1
            ELSE bucket.minute_count + 1
        END,
        hour_start = v_hour,
        hour_count = CASE
            WHEN bucket.hour_start < v_hour THEN 1
            ELSE bucket.hour_count + 1
        END
    WHERE bucket.organization_id = p_organization_id
        AND bucket.minute_start <= v_minute
        AND bucket.hour_start <= v_hour
        AND (
            bucket.minute_start < v_minute
            OR bucket.minute_count < 10
        )
        AND (
            bucket.hour_start < v_hour
            OR bucket.hour_count < 100
        )
    RETURNING true INTO v_allowed;

    RETURN COALESCE(v_allowed, false);
END;
$$;

REVOKE ALL ON FUNCTION
commerce_internal.consume_checkout_attempt(uuid, uuid)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
commerce_internal.consume_checkout_attempt(uuid, uuid)
TO service_role;

CREATE FUNCTION public.commerce_consume_checkout_attempt(
    p_organization_id uuid,
    p_storefront_id uuid
)
RETURNS boolean
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
    SELECT commerce_internal.consume_checkout_attempt(
        p_organization_id,
        p_storefront_id
    );
$$;

REVOKE ALL ON FUNCTION
public.commerce_consume_checkout_attempt(uuid, uuid)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
public.commerce_consume_checkout_attempt(uuid, uuid)
TO service_role;

COMMIT;
