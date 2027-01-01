import "server-only"

import { createAdminClient } from "../../supabase/admin"

type AuthorizedPurchase = Readonly<{
  organizationId: string
  storefrontId: string
  orderId: string
  entitlementId: string
}>

/**
 * Internal delivery helper.
 *
 * The caller must independently authorize the buyer.
 * An order ID is not proof of customer ownership.
 * Never expose this directly as a public endpoint.
 */
export async function createCommerceDownloadLink(
  purchase: AuthorizedPurchase,
): Promise<string> {
  if (
    process.env.COMMERCE_DIGITAL_DELIVERY_ENABLED !== "true"
  ) {
    throw new Error("Digital delivery is disabled")
  }

  const admin = createAdminClient()

  const { data, error } = await admin.rpc(
    "commerce_get_download_asset",
    {
      p_organization_id: purchase.organizationId,
      p_storefront_id: purchase.storefrontId,
      p_order_id: purchase.orderId,
      p_entitlement_id: purchase.entitlementId,
    },
  )

  if (
    error ||
    !data ||
    typeof data !== "object" ||
    Array.isArray(data) ||
    data.bucket_id !== "commerce-assets" ||
    typeof data.object_path !== "string" ||
    !data.object_path.startsWith(
      `${purchase.organizationId}/`,
    ) ||
    typeof data.file_name !== "string" ||
    /[/\\\x00-\x1f]/.test(data.file_name)
  ) {
    throw new Error("Download unavailable")
  }

  const signed = await admin.storage
    .from("commerce-assets")
    .createSignedUrl(
      data.object_path,
      60,
      { download: data.file_name },
    )

  if (signed.error || !signed.data?.signedUrl) {
    throw new Error("Download authorization failed")
  }

  return signed.data.signedUrl
}
