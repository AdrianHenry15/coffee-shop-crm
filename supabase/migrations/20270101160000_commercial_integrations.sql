BEGIN;
CREATE FUNCTION public.commerce_read_perks(p_key_hash text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE scope record;
  access record;
BEGIN
  SELECT w.organization_id,c.api_key_hash,o.slug INTO scope
  FROM private.commerce_website_scopes w
  JOIN public.catalog_website_connections c ON c.id=w.connection_id AND c.organization_id=w.organization_id AND c.enabled
  JOIN public.commerce_storefronts s ON s.id=w.storefront_id AND s.organization_id=w.organization_id AND s.status='active'
  JOIN public.organizations o ON o.id=w.organization_id
  WHERE w.key_hash=p_key_hash FOR SHARE OF w,c,s;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT * INTO access FROM public.consume_catalog_website_request(scope.api_key_hash);
  IF NOT FOUND OR access.organization_id IS DISTINCT FROM scope.organization_id THEN RETURN NULL; END IF;
  IF NOT access.allowed THEN RETURN jsonb_build_object('retryAfter',access.retry_after); END IF;
  PERFORM private.require_crm_capacity_access(scope.organization_id);
  RETURN jsonb_build_object('merchant',scope.slug,'offers',(
    SELECT coalesce(jsonb_agg(jsonb_build_object('title',a.title,'points',a.cost,'until',a.ends,
      'purchaseRequired',a.purchase_required) ORDER BY a.ends,a.id),'[]')
    FROM private.reward_offers a WHERE a.org=scope.organization_id AND current_date BETWEEN a.starts AND a.ends
      AND (SELECT count(*) FROM private.reward_ledger WHERE offer=a.id)<a.capacity));
END;
$$;
REVOKE ALL ON FUNCTION public.commerce_read_perks(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.commerce_read_perks(text) TO service_role;

CREATE FUNCTION public.consumer_downloads(p_order uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('organizationId',o.organization_id,'storefrontId',o.storefront_id,
    'orderId',o.id,'entitlementId',e.id,'name',i.product_name)), '[]')
  FROM public.commerce_orders o
  JOIN public.commerce_order_items i ON i.order_id=o.id AND i.organization_id=o.organization_id
  JOIN public.commerce_entitlements e ON e.order_item_id=i.id AND e.organization_id=o.organization_id AND e.status='active'
  JOIN private.reward_members m ON m.org=o.organization_id AND m.member=auth.uid() AND m.active
  JOIN auth.users u ON u.id=m.member AND u.email_confirmed_at IS NOT NULL AND lower(u.email)=lower(o.customer_email)
  WHERE o.id=p_order AND o.status='confirmed';
$$;
REVOKE ALL ON FUNCTION public.consumer_downloads(uuid) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.consumer_downloads(uuid) TO authenticated;
COMMIT;
