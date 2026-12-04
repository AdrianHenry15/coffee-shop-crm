CREATE FUNCTION public.submit_website_lead(
  p_api_key_hash text,
  p_submission_id uuid,
  p_name text,
  p_email text,
  p_phone text,
  p_message text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_connection_id uuid;
  v_organization_id uuid;
  v_form_id uuid;

  v_name text := btrim(p_name);
  v_email text := lower(btrim(p_email));
  v_phone text := NULLIF(btrim(p_phone), '');
  v_message text := btrim(p_message);

  v_payload_hash text;
  v_existing_hash text;
  v_hour_count bigint;
  v_day_count bigint;
  v_now timestamptz;
BEGIN
  IF p_api_key_hash IS NULL
    OR p_api_key_hash !~ '^[0-9a-f]{64}$'
  THEN
    RAISE EXCEPTION 'Website lead connection is unavailable'
      USING ERRCODE = '42501';
  END IF;

  -- Identify the workspace before acquiring its lock.
  SELECT
    connection.id,
    connection.organization_id,
    connection.form_id
  INTO
    v_connection_id,
    v_organization_id,
    v_form_id
  FROM private.website_lead_connections AS connection
  WHERE connection.api_key_hash = p_api_key_hash
    AND connection.enabled = true;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Website lead connection is unavailable'
      USING ERRCODE = '42501';
  END IF;

  -- Match configuration and existing lead-submission lock order.
  -- This also serializes retries and capacity checks.
  PERFORM 1
  FROM public.organizations
  WHERE id = v_organization_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Website lead connection is unavailable'
      USING ERRCODE = '42501';
  END IF;

  -- Recheck after locking in case the key was rotated or disabled.
  -- Disabling the workspace contact form also stops website delivery.
  PERFORM 1
  FROM private.website_lead_connections AS connection
  JOIN public.organization_lead_forms AS form
    ON form.id = connection.form_id
    AND form.organization_id = connection.organization_id
  WHERE connection.id = v_connection_id
    AND connection.organization_id = v_organization_id
    AND connection.form_id = v_form_id
    AND connection.api_key_hash = p_api_key_hash
    AND connection.enabled = true
    AND form.enabled = true;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Website lead connection is unavailable'
      USING ERRCODE = '42501';
  END IF;

  IF p_submission_id IS NULL THEN
    RAISE EXCEPTION 'Invalid submission'
      USING ERRCODE = '22023';
  END IF;

  IF v_name IS NULL
    OR length(v_name) NOT BETWEEN 1 AND 200
  THEN
    RAISE EXCEPTION 'Enter a name containing 1–200 characters'
      USING ERRCODE = '22023';
  END IF;

  IF v_email IS NULL
    OR length(v_email) > 254
    OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
  THEN
    RAISE EXCEPTION 'Enter a valid email address'
      USING ERRCODE = '22023';
  END IF;

  IF v_phone IS NOT NULL AND (
    length(v_phone) > 50
    OR length(regexp_replace(v_phone, '[^0-9]', '', 'g'))
      NOT BETWEEN 7 AND 15
  ) THEN
    RAISE EXCEPTION 'Enter a valid phone number'
      USING ERRCODE = '22023';
  END IF;

  IF v_message IS NULL
    OR length(v_message) NOT BETWEEN 1 AND 16000
  THEN
    RAISE EXCEPTION 'Enter a message containing 1–16,000 characters'
      USING ERRCODE = '22023';
  END IF;

  -- Same normalized receipt format used by the hosted contact form.
  -- This hash compares retry payloads; it is not a credential hash.
  v_payload_hash := md5(
    jsonb_build_object(
      'name', v_name,
      'email', v_email,
      'phone', v_phone,
      'message', v_message
    )::text
  );

  SELECT receipt.payload_hash
  INTO v_existing_hash
  FROM private.public_lead_submission_receipts AS receipt
  WHERE receipt.form_id = v_form_id
    AND receipt.submission_id = p_submission_id;

  IF FOUND THEN
    IF v_existing_hash IS DISTINCT FROM v_payload_hash THEN
      RAISE EXCEPTION 'Submission ID was already used for another message'
        USING ERRCODE = '22023';
    END IF;

    RETURN;
  END IF;

  v_now := clock_timestamp();

  -- Share the form's existing limits across hosted and website requests.
  SELECT
    count(*) FILTER (
      WHERE receipt.created_at >= v_now - interval '1 hour'
    ),
    count(*)
  INTO v_hour_count, v_day_count
  FROM private.public_lead_submission_receipts AS receipt
  WHERE receipt.form_id = v_form_id
    AND receipt.created_at >= v_now - interval '24 hours';

  IF v_hour_count >= 20 OR v_day_count >= 100 THEN
    RAISE EXCEPTION 'Contact form submission limit reached'
      USING ERRCODE = 'P0001';
  END IF;

  -- Existing triggers enforce subscription status and lead capacity.
  INSERT INTO public.leads (
    organization_id,
    name,
    email,
    phone,
    notes,
    status,
    source,
    source_form_id
  )
  VALUES (
    v_organization_id,
    v_name,
    v_email,
    v_phone,
    v_message,
    'new',
    'website_form',
    v_form_id
  );

  -- The receipt and lead commit together or roll back together.
  INSERT INTO private.public_lead_submission_receipts (
    form_id,
    submission_id,
    payload_hash,
    created_at
  )
  VALUES (
    v_form_id,
    p_submission_id,
    v_payload_hash,
    v_now
  );
END;
$$;

REVOKE ALL ON FUNCTION public.submit_website_lead(
  text, uuid, text, text, text, text
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.submit_website_lead(
  text, uuid, text, text, text, text
)
TO service_role;