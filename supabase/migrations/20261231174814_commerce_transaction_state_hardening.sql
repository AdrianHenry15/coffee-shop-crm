BEGIN;

-- HARD-002: Enforce storefront consistency.

ALTER TABLE public.commerce_orders
ADD CONSTRAINT commerce_orders_id_org_storefront_key
UNIQUE (id, organization_id, storefront_id);

ALTER TABLE public.commerce_idempotency_requests
ADD CONSTRAINT commerce_idempotency_order_storefront_fkey
FOREIGN KEY (order_id, organization_id, storefront_id)
REFERENCES public.commerce_orders (
    id,
    organization_id,
    storefront_id
)
ON DELETE RESTRICT;

-- HARD-003: Fail closed until verified provider
-- integrations and transaction state machines exist.

ALTER TABLE public.commerce_orders
ADD CONSTRAINT commerce_orders_foundation_state_check
CHECK (status IN ('draft', 'cancelled'));

ALTER TABLE public.commerce_payments
ADD CONSTRAINT commerce_payments_foundation_state_check
CHECK (status IN ('pending', 'failed', 'cancelled'));

ALTER TABLE public.commerce_fulfillments
ADD CONSTRAINT commerce_fulfillments_foundation_state_check
CHECK (
    status IN ('pending', 'failed', 'cancelled')
    AND external_order_ref IS NULL
);

ALTER TABLE public.commerce_shipments
ADD CONSTRAINT commerce_shipments_foundation_state_check
CHECK (
    status = 'pending'
    AND shipped_at IS NULL
    AND delivered_at IS NULL
    AND tracking_number IS NULL
);

COMMENT ON CONSTRAINT commerce_orders_foundation_state_check
ON public.commerce_orders
IS 'Temporary foundation gate. Replace with verified payment and order state transitions during Commerce checkout integration.';

COMMENT ON CONSTRAINT commerce_payments_foundation_state_check
ON public.commerce_payments
IS 'Temporary foundation gate. Unverified payment success is prohibited.';

COMMENT ON CONSTRAINT commerce_fulfillments_foundation_state_check
ON public.commerce_fulfillments
IS 'Temporary foundation gate. External fulfillment execution is prohibited.';

COMMENT ON CONSTRAINT commerce_shipments_foundation_state_check
ON public.commerce_shipments
IS 'Temporary foundation gate. Shipment progression requires future verified fulfillment integration.';

COMMIT;
