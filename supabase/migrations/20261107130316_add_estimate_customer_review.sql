CREATE TABLE private.estimate_review_links (
  estimate_id uuid PRIMARY KEY
    REFERENCES public.estimates(id) ON DELETE CASCADE,
  token_hash text NOT NULL UNIQUE
    CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  recipient_email text NOT NULL,
  expires_at timestamptz NOT NULL,
  response text CHECK (response IN ('accepted', 'declined')),
  responded_at timestamptz,
  CONSTRAINT estimate_review_response_pair
    CHECK ((response IS NULL) = (responded_at IS NULL))
);

ALTER TABLE private.estimate_review_links ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE private.estimate_review_links
FROM PUBLIC, anon, authenticated, service_role;


CREATE FUNCTION public.issue_estimate_review_link(
  p_organization_id uuid,
  p_estimate_id uuid,
  p_token_hash text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_estimate public.estimates%ROWTYPE;
  v_email text;
BEGIN
  IF NOT public.has_current_legal_acceptance() THEN
    RAISE EXCEPTION 'Current legal acceptance is required'
      USING ERRCODE = '42501';
  END IF;

  IF NOT private.can_manage_business_records(p_organization_id) THEN
    RAISE EXCEPTION 'Workspace management access required'
      USING ERRCODE = '42501';
  END IF;

  IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Invalid review token hash'
      USING ERRCODE = '22023';
  END IF;

  -- Item edits also lock this estimate row.
  SELECT estimate.*
  INTO v_estimate
  FROM public.estimates AS estimate
  WHERE estimate.id = p_estimate_id
    AND estimate.organization_id = p_organization_id
  FOR UPDATE;

  IF NOT FOUND OR v_estimate.status NOT IN ('draft', 'sent') THEN
    RAISE EXCEPTION 'Estimate is unavailable for sharing'
      USING ERRCODE = 'P0002';
  END IF;

  SELECT btrim(customer.email)
  INTO v_email
  FROM public.customers AS customer
  WHERE customer.id = v_estimate.customer_id
    AND customer.organization_id = p_organization_id
    AND customer.deleted_at IS NULL
  FOR SHARE;

  IF v_email IS NULL
    OR length(v_email) > 254
    OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
  THEN
    RAISE EXCEPTION 'An active customer with a valid email is required'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.estimate_items AS item
    WHERE item.estimate_id = p_estimate_id
      AND item.organization_id = p_organization_id
  ) THEN
    RAISE EXCEPTION 'Add at least one estimate item before sharing'
      USING ERRCODE = '22023';
  END IF;

  IF v_estimate.status = 'draft' THEN
    UPDATE public.estimates
    SET status = 'sent'
    WHERE id = p_estimate_id
      AND organization_id = p_organization_id;
  END IF;

  INSERT INTO private.estimate_review_links (
    estimate_id, token_hash, recipient_email, expires_at
  )
  VALUES (
    p_estimate_id, p_token_hash, v_email,
    clock_timestamp() + interval '7 days'
  )
  ON CONFLICT (estimate_id) DO UPDATE SET
    token_hash = EXCLUDED.token_hash,
    recipient_email = EXCLUDED.recipient_email,
    expires_at = EXCLUDED.expires_at;

  RETURN v_email;
END;
$$;

REVOKE ALL ON FUNCTION public.issue_estimate_review_link(uuid, uuid, text)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.issue_estimate_review_link(uuid, uuid, text)
TO authenticated;


CREATE FUNCTION public.get_estimate_customer_review(p_token_hash text)
RETURNS TABLE (
  workspace_name text,
  status text,
  expires_at timestamptz,
  items jsonb
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT
    organization.name,
    estimate.status,
    link.expires_at,
    (
      SELECT jsonb_agg(
        jsonb_build_object(
          'description', item.description,
          'quantity', item.quantity,
          'unit_price_cents', item.unit_price_cents
        )
        ORDER BY item.position, item.id
      )
      FROM public.estimate_items AS item
      WHERE item.estimate_id = estimate.id
        AND item.organization_id = estimate.organization_id
    )
  FROM private.estimate_review_links AS link
  JOIN public.estimates AS estimate ON estimate.id = link.estimate_id
  JOIN public.organizations AS organization
    ON organization.id = estimate.organization_id
  JOIN public.customers AS customer
    ON customer.id = estimate.customer_id
    AND customer.organization_id = estimate.organization_id
  WHERE link.token_hash = p_token_hash
    AND link.expires_at > statement_timestamp()
    AND customer.deleted_at IS NULL
    AND btrim(customer.email) = link.recipient_email
    AND estimate.status IN ('sent', 'accepted', 'declined');
$$;

REVOKE ALL ON FUNCTION public.get_estimate_customer_review(text)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.get_estimate_customer_review(text)
TO service_role;


CREATE FUNCTION public.respond_to_estimate_review(
  p_token_hash text,
  p_response text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_estimate_id uuid;
  v_estimate public.estimates%ROWTYPE;
  v_link private.estimate_review_links%ROWTYPE;
BEGIN
  IF p_response IS NULL OR p_response NOT IN ('accepted', 'declined') THEN
    RAISE EXCEPTION 'Invalid estimate response'
      USING ERRCODE = '22023';
  END IF;

  SELECT link.estimate_id
  INTO v_estimate_id
  FROM private.estimate_review_links AS link
  WHERE link.token_hash = p_token_hash;

  -- Lock the estimate first, matching the link issuance order.
  SELECT estimate.*
  INTO v_estimate
  FROM public.estimates AS estimate
  WHERE estimate.id = v_estimate_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Estimate review link is unavailable'
      USING ERRCODE = 'P0002';
  END IF;

  -- Recheck the token after locking because a resend can replace it.
  SELECT link.*
  INTO v_link
  FROM private.estimate_review_links AS link
  WHERE link.estimate_id = v_estimate_id
    AND link.token_hash = p_token_hash
    AND link.expires_at > clock_timestamp();

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Estimate review link is unavailable'
      USING ERRCODE = 'P0002';
  END IF;

  PERFORM 1
  FROM public.customers AS customer
  WHERE customer.id = v_estimate.customer_id
    AND customer.organization_id = v_estimate.organization_id
    AND customer.deleted_at IS NULL
    AND btrim(customer.email) = v_link.recipient_email
  FOR SHARE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Estimate review link is unavailable'
      USING ERRCODE = 'P0002';
  END IF;

  IF v_link.response = p_response AND v_estimate.status = p_response THEN
    RETURN p_response;
  END IF;

  IF v_estimate.status <> 'sent' OR v_link.response IS NOT NULL THEN
    RAISE EXCEPTION 'This estimate already has a final status'
      USING ERRCODE = '23514';
  END IF;

  UPDATE public.estimates
  SET status = p_response
  WHERE id = v_estimate_id
    AND organization_id = v_estimate.organization_id;

  UPDATE private.estimate_review_links
  SET response = p_response,
      responded_at = clock_timestamp()
  WHERE estimate_id = v_estimate_id;

  RETURN p_response;
END;
$$;

REVOKE ALL ON FUNCTION public.respond_to_estimate_review(text, text)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.respond_to_estimate_review(text, text)
TO service_role;