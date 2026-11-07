CREATE FUNCTION public.get_estimate_review_response(
  p_organization_id uuid,
  p_estimate_id uuid
)
RETURNS TABLE (
  response text,
  responded_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT link.response, link.responded_at
  FROM private.estimate_review_links AS link
  JOIN public.estimates AS estimate ON estimate.id = link.estimate_id
  WHERE estimate.id = p_estimate_id
    AND estimate.organization_id = p_organization_id
    AND link.response IS NOT NULL
    AND (SELECT public.has_current_legal_acceptance())
    AND (SELECT private.can_manage_business_records(p_organization_id));
$$;

REVOKE ALL ON FUNCTION public.get_estimate_review_response(uuid, uuid)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.get_estimate_review_response(uuid, uuid)
TO authenticated;