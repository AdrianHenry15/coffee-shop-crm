CREATE FUNCTION public.revoke_estimate_review_link(
  p_organization_id uuid,
  p_estimate_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.has_current_legal_acceptance()
    OR NOT private.can_manage_business_records(p_organization_id)
  THEN
    RAISE EXCEPTION 'Workspace management access required'
      USING ERRCODE = '42501';
  END IF;

  -- Use the same lock order as link issuance and customer responses.
  PERFORM 1
  FROM public.estimates
  WHERE id = p_estimate_id
    AND organization_id = p_organization_id
    AND status = 'sent'
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  UPDATE private.estimate_review_links
  SET expires_at = clock_timestamp()
  WHERE estimate_id = p_estimate_id
    AND response IS NULL
    AND expires_at > clock_timestamp();

  RETURN FOUND;
END;
$$;

REVOKE ALL ON FUNCTION public.revoke_estimate_review_link(uuid, uuid)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.revoke_estimate_review_link(uuid, uuid)
TO authenticated;