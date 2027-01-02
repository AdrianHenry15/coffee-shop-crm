BEGIN;

CREATE TABLE private.commerce_refunds (
  payment_id uuid NOT NULL,
  organization_id uuid NOT NULL,
  refund_ref text NOT NULL CHECK (refund_ref ~ '^re_[A-Za-z0-9]+$'),
  cents bigint NOT NULL CHECK (cents BETWEEN 1 AND 99999999),
  occurred_at timestamptz NOT NULL,
  PRIMARY KEY (payment_id,refund_ref),
  FOREIGN KEY (payment_id,organization_id) REFERENCES public.commerce_payments(id,organization_id)
);
CREATE TABLE private.commerce_processor_fees (
  payment_id uuid PRIMARY KEY,
  organization_id uuid NOT NULL,
  transaction_ref text NOT NULL CHECK (transaction_ref ~ '^txn_[A-Za-z0-9]+$'),
  cents bigint NOT NULL CHECK (cents BETWEEN 0 AND 99999999),
  occurred_at timestamptz NOT NULL,
  FOREIGN KEY (payment_id,organization_id) REFERENCES public.commerce_payments(id,organization_id)
);
ALTER TABLE private.commerce_refunds ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.commerce_processor_fees ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.commerce_refunds,private.commerce_processor_fees FROM PUBLIC,anon,authenticated,service_role;

CREATE VIEW private.commerce_refund_totals WITH (security_invoker=true) AS
SELECT p.id AS payment_id,p.order_id,p.organization_id,sum(r.cents)::bigint AS cents
FROM public.commerce_payments p JOIN private.commerce_refunds r ON r.payment_id=p.id AND r.organization_id=p.organization_id
GROUP BY p.id,p.order_id,p.organization_id;
REVOKE ALL ON private.commerce_refund_totals FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.commerce_record_stripe_settlement(
  p_organization_id uuid,p_order_id uuid,p_account_ref text,p_payment_ref text,p_kind text,
  p_reference text,p_cents bigint,p_occurred_at timestamptz
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
  payment public.commerce_payments;
  refunded bigint;
BEGIN
  IF current_setting('role',true) IS DISTINCT FROM 'service_role' OR auth.uid() IS NOT NULL THEN
    RAISE EXCEPTION 'Payment authorization required' USING ERRCODE='42501';
  END IF;

  -- Serialize reward claims and shipment changes with reconciliation.
  PERFORM 1 FROM public.organizations WHERE id=p_organization_id FOR UPDATE;
  PERFORM 1 FROM public.commerce_orders WHERE id=p_order_id AND organization_id=p_organization_id FOR UPDATE;
  SELECT p.* INTO payment FROM public.commerce_payments p
  JOIN private.verified_commerce_orders o ON o.id=p.order_id AND o.organization_id=p.organization_id
  WHERE p.order_id=p_order_id AND p.organization_id=p_organization_id AND p.provider='stripe'
    AND p.provider_account_ref=p_account_ref AND p.provider_payment_ref=p_payment_ref AND p.status='succeeded';
  IF NOT FOUND THEN RAISE EXCEPTION 'Verified payment unavailable'; END IF;

  IF p_kind='refund' THEN
    INSERT INTO private.commerce_refunds VALUES(payment.id,p_organization_id,p_reference,p_cents,p_occurred_at)
    ON CONFLICT(payment_id,refund_ref) DO NOTHING;
    IF NOT EXISTS(SELECT 1 FROM private.commerce_refunds WHERE payment_id=payment.id AND refund_ref=p_reference
      AND cents=p_cents AND occurred_at=p_occurred_at) THEN RAISE EXCEPTION 'Refund identity mismatch'; END IF;
    SELECT cents INTO refunded FROM private.commerce_refund_totals WHERE payment_id=payment.id;
    IF refunded>payment.amount_cents THEN RAISE EXCEPTION 'Refunds exceed verified payment'; END IF;
    IF refunded=payment.amount_cents THEN
      UPDATE public.commerce_entitlements e SET status='revoked',revoked_at=now()
      FROM public.commerce_order_items i
      WHERE i.id=e.order_item_id AND i.order_id=p_order_id AND i.organization_id=p_organization_id
        AND e.organization_id=p_organization_id AND e.status IN ('pending','active');
      UPDATE public.commerce_fulfillments f SET status='cancelled'
      FROM public.commerce_order_items i
      WHERE i.id=f.order_item_id AND i.order_id=p_order_id AND i.organization_id=p_organization_id
        AND f.organization_id=p_organization_id AND f.status='pending'
        AND NOT EXISTS(SELECT 1 FROM public.commerce_shipments s WHERE s.fulfillment_id=f.id AND s.organization_id=p_organization_id);
    END IF;
  ELSIF p_kind='fee' THEN
    IF p_cents>payment.amount_cents THEN RAISE EXCEPTION 'Fee exceeds verified payment'; END IF;
    INSERT INTO private.commerce_processor_fees VALUES(payment.id,p_organization_id,p_reference,p_cents,p_occurred_at)
    ON CONFLICT(payment_id) DO NOTHING;
    IF NOT EXISTS(SELECT 1 FROM private.commerce_processor_fees WHERE payment_id=payment.id
      AND transaction_ref=p_reference AND cents=p_cents AND occurred_at=p_occurred_at)
      THEN RAISE EXCEPTION 'Fee identity mismatch'; END IF;
  ELSE RAISE EXCEPTION 'Unknown settlement kind';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.commerce_record_stripe_settlement(uuid,uuid,text,text,text,text,bigint,timestamptz)
FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.commerce_record_stripe_settlement(uuid,uuid,text,text,text,text,bigint,timestamptz)
TO service_role;

COMMIT;
