CREATE FUNCTION public.list_website_lead_connections(
  p_organization_id uuid
)
RETURNS TABLE (
  id uuid,
  name text,
  enabled boolean
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL
    OR NOT public.has_current_legal_acceptance()
  THEN
    RAISE EXCEPTION 'Workspace management access required'
      USING ERRCODE = '42501';
  END IF;

  IF NOT private.can_manage_business_records(p_organization_id) THEN
    RAISE EXCEPTION 'Workspace management access required'
      USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT
    connection.id,
    connection.name,
    connection.enabled
  FROM private.website_lead_connections AS connection
  WHERE connection.organization_id = p_organization_id
  ORDER BY connection.created_at, connection.id;
END;
$$;

REVOKE ALL ON FUNCTION public.list_website_lead_connections(uuid)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.list_website_lead_connections(uuid)
TO authenticated;