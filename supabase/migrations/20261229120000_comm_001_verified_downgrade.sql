BEGIN;

CREATE FUNCTION public.complete_stripe_subscription_downgrade(
  p_change_id uuid, p_customer_id text, p_subscription_id text,
  p_schedule_id text, p_price_id text, p_period_start timestamptz
) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  subscription public.organization_subscriptions%ROWTYPE;
  change public.stripe_subscription_changes%ROWTYPE;
BEGIN
  SELECT s.* INTO STRICT subscription
  FROM public.organization_subscriptions s
  JOIN public.stripe_subscription_changes c USING (organization_id)
  WHERE c.id = p_change_id FOR UPDATE OF s;

  SELECT * INTO STRICT change FROM public.stripe_subscription_changes
  WHERE id = p_change_id FOR UPDATE;

  IF change.change_type <> 'downgrade'
    OR change.stripe_subscription_id IS DISTINCT FROM p_subscription_id
    OR subscription.stripe_subscription_id IS DISTINCT FROM p_subscription_id
    OR subscription.stripe_customer_id IS DISTINCT FROM p_customer_id
    OR change.stripe_schedule_id IS DISTINCT FROM p_schedule_id
    OR NULLIF(p_schedule_id, '') IS NULL OR NULLIF(p_price_id, '') IS NULL
    OR p_period_start IS NULL OR change.effective_at IS NULL
    OR p_period_start < change.effective_at THEN
    RAISE EXCEPTION 'Downgrade verification failed';
  END IF;

  IF change.status = 'completed' AND subscription.plan_id = 'starter'
    AND subscription.stripe_price_id = p_price_id THEN
    RETURN;
  END IF;

  IF change.status <> 'scheduled' OR subscription.plan_id <> 'pro'
    OR subscription.status <> 'active'
    OR subscription.stripe_subscription_status IS DISTINCT FROM 'active'
    OR subscription.stripe_price_id = p_price_id THEN
    RAISE EXCEPTION 'Downgrade is not eligible for completion';
  END IF;

  -- Existing entitlement triggers reconcile legacy allowances on plan change.
  UPDATE public.organization_subscriptions
  SET plan_id = 'starter', stripe_price_id = p_price_id, updated_at = now()
  WHERE organization_id = change.organization_id;

  UPDATE public.stripe_subscription_changes SET status = 'completed', updated_at = now()
  WHERE id = change.id;
END;
$$;

REVOKE ALL ON FUNCTION public.complete_stripe_subscription_downgrade(
  uuid, text, text, text, text, timestamptz
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.complete_stripe_subscription_downgrade(
  uuid, text, text, text, text, timestamptz
) TO service_role;

COMMIT;
