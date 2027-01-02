BEGIN;

-- Explicitly allow isolated test merchants. Production leaves this table empty.
CREATE TABLE private.commerce_test_reward_merchants (
  organization_id uuid PRIMARY KEY REFERENCES public.organizations(id) ON DELETE CASCADE
);
ALTER TABLE private.commerce_test_reward_merchants ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.commerce_test_reward_merchants FROM PUBLIC, anon, authenticated, service_role;

ALTER FUNCTION public.consumer_portal(text, jsonb) SET SCHEMA private;
REVOKE ALL ON FUNCTION private.consumer_portal(text, jsonb) FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.consumer_portal(p_action text, p_data jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  merchant uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in required';
  END IF;

  IF p_action IN ('earn', 'redeem') THEN
    SELECT id INTO merchant FROM public.organizations WHERE slug = p_data->>'slug' FOR UPDATE;
    IF NOT EXISTS (
      SELECT 1 FROM private.commerce_test_reward_merchants WHERE organization_id = merchant
    ) AND (
      p_action = 'earn' OR EXISTS (
        SELECT 1 FROM private.reward_offers
        WHERE org = merchant AND id = (p_data->>'id')::uuid AND purchase_required
      )
    ) THEN
      RAISE EXCEPTION 'Test purchase rewards are unavailable' USING ERRCODE = '42501';
    END IF;
  END IF;

  RETURN private.consumer_portal(p_action, p_data);
END;
$$;

REVOKE ALL ON FUNCTION public.consumer_portal(text, jsonb) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.consumer_portal(text, jsonb) TO authenticated;

COMMIT;
