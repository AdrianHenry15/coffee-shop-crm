BEGIN;

-- Private storage for purchased digital products.

INSERT INTO storage.buckets (
    id, name, public, file_size_limit
)
VALUES (
    'commerce-assets',
    'commerce-assets',
    false,
    52428800
);

CREATE POLICY commerce_assets_no_client_access
ON storage.objects
AS RESTRICTIVE
FOR ALL
TO anon, authenticated
USING (bucket_id <> 'commerce-assets')
WITH CHECK (bucket_id <> 'commerce-assets');

-- Storage allocation and immutable asset lifecycle.

CREATE OR REPLACE FUNCTION private.guard_commerce_digital_asset()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
    v_allocation public.commerce_storage_allocations%ROWTYPE;
    v_used bigint;
    v_path text;
BEGIN
    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION 'Digital asset requires READ COMMITTED'
            USING ERRCODE = '0A000';
    END IF;

    IF TG_OP = 'UPDATE' THEN
        IF ROW(
            NEW.id, NEW.organization_id,
            NEW.asset_key, NEW.version_number,
            NEW.file_name, NEW.content_type,
            NEW.size_bytes, NEW.sha256, NEW.bucket_id
        ) IS DISTINCT FROM ROW(
            OLD.id, OLD.organization_id,
            OLD.asset_key, OLD.version_number,
            OLD.file_name, OLD.content_type,
            OLD.size_bytes, OLD.sha256, OLD.bucket_id
        ) THEN
            RAISE EXCEPTION 'Digital asset version is immutable'
                USING ERRCODE = '23514';
        END IF;

        IF NEW.status <> OLD.status AND NOT (
            (OLD.status = 'draft' AND NEW.status = 'reserved')
            OR
            (OLD.status = 'reserved' AND NEW.status IN (
                'ready', 'quarantined'
            ))
            OR
            (OLD.status = 'ready' AND NEW.status IN (
                'retired', 'quarantined'
            ))
            OR
            (OLD.status = 'retired' AND NEW.status = 'quarantined')
        ) THEN
            RAISE EXCEPTION 'Invalid digital asset transition'
                USING ERRCODE = '23514';
        END IF;

        NEW.created_at := OLD.created_at;
        NEW.updated_at := now();

    ELSIF NEW.status <> 'draft' THEN
        RAISE EXCEPTION 'New digital assets must be drafts'
            USING ERRCODE = '23514';
    END IF;

    IF NEW.status IN ('reserved', 'ready') THEN

        SELECT *
        INTO v_allocation
        FROM public.commerce_storage_allocations
        WHERE organization_id = NEW.organization_id
        FOR UPDATE;

        IF NOT FOUND OR NOT v_allocation.enabled THEN
            RAISE EXCEPTION 'Commerce storage is unavailable'
                USING ERRCODE = '23514';
        END IF;

        SELECT coalesce(sum(size_bytes), 0)
        INTO v_used
        FROM public.commerce_digital_assets
        WHERE organization_id = NEW.organization_id
          AND id <> NEW.id
          AND status <> 'draft';

        IF NEW.size_bytes > 52428800
           OR v_used + NEW.size_bytes > v_allocation.max_bytes
        THEN
            RAISE EXCEPTION 'Commerce storage capacity exceeded'
                USING ERRCODE = '23514';
        END IF;

        IF NEW.status = 'ready' THEN

            v_path :=
                NEW.organization_id::text || '/' ||
                NEW.asset_key::text || '/' ||
                NEW.version_number::text || '/' ||
                NEW.id::text;

            IF NOT EXISTS (
                SELECT 1
                FROM storage.objects
                WHERE bucket_id = 'commerce-assets'
                  AND name = v_path
                  AND metadata->>'size' = NEW.size_bytes::text
            ) THEN
                RAISE EXCEPTION 'Stored asset unavailable or incorrect size'
                    USING ERRCODE = '23514';
            END IF;

        END IF;
    END IF;

    RETURN NEW;
END;
$$;

-- Purchased asset versions are frozen independently
-- of future catalog edits.

CREATE TABLE commerce_internal.purchased_assets (
    entitlement_id uuid PRIMARY KEY
        REFERENCES public.commerce_entitlements(id)
        ON DELETE RESTRICT,

    reservation_id uuid NOT NULL
        REFERENCES public.commerce_checkout_reservations(id)
        ON DELETE RESTRICT,

    created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE commerce_internal.purchased_assets
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON commerce_internal.purchased_assets
FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION private.snapshot_commerce_purchase_assets()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    WITH purchased AS (
        INSERT INTO public.commerce_entitlements (
            organization_id,
            order_item_id,
            asset_id
        )
        SELECT DISTINCT
            i.organization_id,
            i.id,
            a.id
        FROM public.commerce_order_items i
        JOIN public.commerce_variant_assets m
          ON m.variant_id = i.source_variant_id
          AND m.organization_id = i.organization_id
        JOIN public.commerce_digital_assets a
          ON a.id = m.asset_id
          AND a.organization_id = i.organization_id
        JOIN public.commerce_storage_allocations s
          ON s.organization_id = a.organization_id
          AND s.enabled
        WHERE i.order_id = NEW.order_id
          AND i.organization_id = NEW.organization_id
          AND i.fulfillment_type = 'digital'
          AND a.status = 'ready'
        RETURNING id
    )
    INSERT INTO commerce_internal.purchased_assets (
        entitlement_id,
        reservation_id
    )
    SELECT id, NEW.id
    FROM purchased;

    IF EXISTS (
        SELECT 1
        FROM public.commerce_order_items i
        WHERE i.order_id = NEW.order_id
          AND i.organization_id = NEW.organization_id
          AND i.fulfillment_type = 'digital'
          AND NOT EXISTS (
              SELECT 1
              FROM public.commerce_entitlements e
              JOIN commerce_internal.purchased_assets p
                ON p.entitlement_id = e.id
              WHERE e.order_item_id = i.id
                AND p.reservation_id = NEW.id
          )
    ) THEN
        RAISE EXCEPTION 'Digital product is not available for delivery'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL
ON FUNCTION private.snapshot_commerce_purchase_assets()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER snapshot_commerce_purchase_assets
AFTER INSERT ON public.commerce_checkout_reservations
FOR EACH ROW
EXECUTE FUNCTION private.snapshot_commerce_purchase_assets();

-- Activate only purchased entitlements belonging
-- to a confirmed order with a successful payment.

CREATE OR REPLACE FUNCTION private.guard_commerce_entitlement()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN

    IF TG_OP = 'UPDATE' THEN

        IF ROW(
            NEW.id, NEW.organization_id,
            NEW.order_item_id, NEW.asset_id
        ) IS DISTINCT FROM ROW(
            OLD.id, OLD.organization_id,
            OLD.order_item_id, OLD.asset_id
        ) THEN
            RAISE EXCEPTION 'Entitlement identity cannot change'
                USING ERRCODE = '23514';
        END IF;

        IF NEW.status <> OLD.status AND NOT (
            (OLD.status = 'pending' AND NEW.status IN (
                'active', 'revoked'
            ))
            OR
            (OLD.status = 'active' AND NEW.status IN (
                'revoked', 'expired'
            ))
        ) THEN
            RAISE EXCEPTION 'Invalid entitlement transition'
                USING ERRCODE = '23514';
        END IF;

        IF OLD.activated_at IS NOT NULL
           AND NEW.activated_at IS DISTINCT FROM OLD.activated_at
        THEN
            RAISE EXCEPTION 'Activation timestamp is immutable'
                USING ERRCODE = '23514';
        END IF;

        NEW.created_at := OLD.created_at;
        NEW.updated_at := now();

    ELSIF NEW.status <> 'pending'
        OR NEW.activated_at IS NOT NULL
    THEN
        RAISE EXCEPTION 'New entitlements must be pending'
            USING ERRCODE = '23514';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.commerce_order_items
        WHERE id = NEW.order_item_id
          AND organization_id = NEW.organization_id
          AND fulfillment_type = 'digital'
    ) THEN
        RAISE EXCEPTION 'Digital purchase required'
            USING ERRCODE = '23514';
    END IF;

    IF NEW.status = 'active' THEN

        IF NOT EXISTS (
            SELECT 1
            FROM commerce_internal.purchased_assets s
            JOIN public.commerce_checkout_reservations r
              ON r.id = s.reservation_id
            JOIN public.commerce_order_items i
              ON i.id = NEW.order_item_id
              AND i.organization_id = NEW.organization_id
              AND i.order_id = r.order_id
            JOIN public.commerce_orders o
              ON o.id = r.order_id
              AND o.organization_id = r.organization_id
            JOIN public.commerce_payments p
              ON p.order_id = o.id
              AND p.organization_id = o.organization_id
              AND p.provider_account_ref = r.provider_account_ref
              AND p.amount_cents = o.total_cents
              AND p.currency = o.currency
            WHERE s.entitlement_id = NEW.id
              AND r.organization_id = NEW.organization_id
              AND r.status = 'session_created'
              AND o.status = 'confirmed'
              AND p.provider = 'stripe'
              AND p.status = 'succeeded'
        ) THEN
            RAISE EXCEPTION 'Verified payment required'
                USING ERRCODE = '23514';
        END IF;

    END IF;

    RETURN NEW;
END;
$$;

CREATE FUNCTION private.activate_commerce_purchase_assets()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN

    IF OLD.status = 'draft' AND NEW.status = 'confirmed' THEN

        UPDATE public.commerce_entitlements e
        SET status = 'active',
            activated_at = now()
        FROM commerce_internal.purchased_assets s
        JOIN public.commerce_checkout_reservations r
          ON r.id = s.reservation_id
        WHERE e.id = s.entitlement_id
          AND e.organization_id = NEW.organization_id
          AND r.order_id = NEW.id
          AND r.organization_id = NEW.organization_id
          AND e.status = 'pending';

    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL
ON FUNCTION private.activate_commerce_purchase_assets()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER activate_commerce_purchase_assets
AFTER UPDATE OF status ON public.commerce_orders
FOR EACH ROW
EXECUTE FUNCTION private.activate_commerce_purchase_assets();

-- Server-only download authorization.

CREATE FUNCTION public.commerce_get_download_asset(
    p_organization_id uuid,
    p_storefront_id uuid,
    p_order_id uuid,
    p_entitlement_id uuid
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT jsonb_build_object(
        'bucket_id', a.bucket_id,
        'object_path', a.object_path,
        'file_name', a.file_name
    )
    FROM public.commerce_entitlements e
    JOIN commerce_internal.purchased_assets s
      ON s.entitlement_id = e.id
    JOIN public.commerce_checkout_reservations r
      ON r.id = s.reservation_id
    JOIN public.commerce_order_items i
      ON i.id = e.order_item_id
      AND i.organization_id = e.organization_id
    JOIN public.commerce_orders o
      ON o.id = i.order_id
      AND o.organization_id = e.organization_id
    JOIN public.commerce_digital_assets a
      ON a.id = e.asset_id
      AND a.organization_id = e.organization_id
    WHERE e.id = p_entitlement_id
      AND e.organization_id = p_organization_id
      AND o.storefront_id = p_storefront_id
      AND o.id = p_order_id
      AND r.order_id = o.id
      AND r.organization_id = o.organization_id
      AND r.storefront_id = o.storefront_id
      AND o.status = 'confirmed'
      AND e.status = 'active'
      AND e.revoked_at IS NULL
      AND (
          e.expires_at IS NULL
          OR e.expires_at > now()
      )
      AND a.status IN ('ready', 'retired')
      AND EXISTS (
          SELECT 1
          FROM public.commerce_payments p
          WHERE p.order_id = o.id
            AND p.organization_id = o.organization_id
            AND p.provider = 'stripe'
            AND p.provider_account_ref = r.provider_account_ref
            AND p.status = 'succeeded'
            AND p.amount_cents = o.total_cents
            AND p.currency = o.currency
      );
$$;

REVOKE ALL ON FUNCTION public.commerce_get_download_asset(
    uuid, uuid, uuid, uuid
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.commerce_get_download_asset(
    uuid, uuid, uuid, uuid
)
TO service_role;

COMMIT;
