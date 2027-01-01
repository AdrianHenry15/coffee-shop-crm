BEGIN;

CREATE TABLE public.commerce_idempotency_requests (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    organization_id uuid NOT NULL,
    storefront_id uuid NOT NULL,

    operation text NOT NULL
        CHECK (operation = 'create_draft_order'),

    idempotency_key uuid NOT NULL,

    request_payload jsonb NOT NULL
        CHECK (
            jsonb_typeof(request_payload) = 'object'
            AND octet_length(request_payload::text) <= 4096
        ),

    order_id uuid NOT NULL,

    created_at timestamptz NOT NULL DEFAULT now(),

    FOREIGN KEY (storefront_id, organization_id)
        REFERENCES public.commerce_storefronts(id, organization_id)
        ON DELETE RESTRICT,

    FOREIGN KEY (order_id, organization_id)
        REFERENCES public.commerce_orders(id, organization_id)
        ON DELETE RESTRICT,

    UNIQUE (
        organization_id,
        storefront_id,
        operation,
        idempotency_key
    ),

    UNIQUE (order_id)
);

CREATE TABLE public.commerce_provider_events (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    organization_id uuid NOT NULL
        REFERENCES public.organizations(id)
        ON DELETE RESTRICT,

    provider text NOT NULL
        CHECK (
            provider ~ '^[a-z][a-z0-9_]{0,49}$'
        ),

    provider_account_ref text NOT NULL
        CHECK (
            length(btrim(provider_account_ref))
                BETWEEN 1 AND 255
        ),

    provider_event_ref text NOT NULL
        CHECK (
            length(btrim(provider_event_ref))
                BETWEEN 1 AND 255
        ),

    event_type text NOT NULL
        CHECK (
            length(btrim(event_type))
                BETWEEN 1 AND 150
        ),

    payload_sha256 text NOT NULL
        CHECK (payload_sha256 ~ '^[a-f0-9]{64}$'),

    environment text NOT NULL DEFAULT 'test'
        CHECK (environment = 'test'),

    status text NOT NULL DEFAULT 'received'
        CHECK (
            status IN (
                'received',
                'quarantined'
            )
        ),

    received_at timestamptz NOT NULL DEFAULT now(),

    UNIQUE (id, organization_id),

    UNIQUE (
        provider,
        environment,
        provider_account_ref,
        provider_event_ref
    )
);

CREATE TABLE public.commerce_outbox (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    organization_id uuid NOT NULL,
    order_id uuid NOT NULL,

    operation text NOT NULL
        CHECK (
            operation IN (
                'create_payment_session',
                'submit_supplier_order',
                'activate_digital_entitlement',
                'send_order_notification'
            )
        ),

    operation_key uuid NOT NULL,

    payload jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (
            jsonb_typeof(payload) = 'object'
            AND octet_length(payload::text) <= 16384
        ),

    status text NOT NULL DEFAULT 'held'
        CHECK (status = 'held'),

    created_at timestamptz NOT NULL DEFAULT now(),

    FOREIGN KEY (order_id, organization_id)
        REFERENCES public.commerce_orders(id, organization_id)
        ON DELETE RESTRICT,

    UNIQUE (
        organization_id,
        operation,
        operation_key
    )
);

CREATE INDEX commerce_provider_events_org_idx
    ON public.commerce_provider_events(
        organization_id, received_at DESC
    );

CREATE INDEX commerce_outbox_order_idx
    ON public.commerce_outbox(
        order_id, organization_id
    );

-- Preserve transaction ledger records.
CREATE FUNCTION private.guard_commerce_ledger()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    RAISE EXCEPTION 'Commerce ledger records are immutable'
        USING ERRCODE = '23514';
END;
$$;

REVOKE ALL ON FUNCTION private.guard_commerce_ledger()
FROM PUBLIC, anon, authenticated, service_role;

DO $$
DECLARE
    v_table text;
BEGIN
    FOREACH v_table IN ARRAY ARRAY[
        'commerce_idempotency_requests',
        'commerce_provider_events',
        'commerce_outbox'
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
            'CREATE TRIGGER guard_commerce_ledger
             BEFORE UPDATE OR DELETE ON public.%I
             FOR EACH ROW
             EXECUTE FUNCTION private.guard_commerce_ledger()',
            v_table
        );
    END LOOP;
END;
$$;

-- Idempotent internal draft order creation.
CREATE FUNCTION private.create_commerce_draft_order_once(
    p_organization_id uuid,
    p_storefront_id uuid,
    p_variant_id uuid,
    p_quantity integer,
    p_customer_email text,
    p_idempotency_key uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    v_request jsonb;
    v_existing public.commerce_idempotency_requests%ROWTYPE;
    v_order_id uuid;
BEGIN
    IF p_organization_id IS NULL
        OR p_storefront_id IS NULL
        OR p_variant_id IS NULL
        OR p_quantity IS NULL
        OR p_quantity NOT BETWEEN 1 AND 100
        OR p_idempotency_key IS NULL
        OR p_customer_email IS NULL
        OR length(btrim(p_customer_email)) > 320
        OR btrim(p_customer_email)
            !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    THEN
        RAISE EXCEPTION 'Invalid idempotent order request'
            USING ERRCODE = '22023';
    END IF;

    -- Use the same organization lock as order creation.
    PERFORM 1
    FROM public.organizations
    WHERE id = p_organization_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Commerce organization unavailable'
            USING ERRCODE = '22023';
    END IF;

    v_request := jsonb_build_object(
        'variant_id', p_variant_id,
        'quantity', p_quantity,
        'customer_email', btrim(p_customer_email)
    );

    SELECT *
    INTO v_existing
    FROM public.commerce_idempotency_requests
    WHERE organization_id = p_organization_id
        AND storefront_id = p_storefront_id
        AND operation = 'create_draft_order'
        AND idempotency_key = p_idempotency_key;

    IF FOUND THEN
        IF v_existing.request_payload
            IS DISTINCT FROM v_request
        THEN
            RAISE EXCEPTION
                'Idempotency key reused with different request'
                USING ERRCODE = '22023';
        END IF;

        RETURN v_existing.order_id;
    END IF;

    v_order_id := private.create_commerce_draft_order(
        p_organization_id,
        p_storefront_id,
        p_variant_id,
        p_quantity,
        p_customer_email
    );

    INSERT INTO public.commerce_idempotency_requests (
        organization_id,
        storefront_id,
        operation,
        idempotency_key,
        request_payload,
        order_id
    )
    VALUES (
        p_organization_id,
        p_storefront_id,
        'create_draft_order',
        p_idempotency_key,
        v_request,
        v_order_id
    );

    RETURN v_order_id;
END;
$$;

REVOKE ALL ON FUNCTION
    private.create_commerce_draft_order_once(
        uuid, uuid, uuid, integer, text, uuid
    )
FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
