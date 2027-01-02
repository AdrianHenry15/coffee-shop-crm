import { createClient } from "@/app/lib/supabase/server"
import { createCommerceDownloadLink } from "@/app/lib/commerce/server/digital-delivery"

export async function GET(request: Request) {
  const query = new URL(request.url).searchParams
  const order = query.get("order")
  const unavailable = () => new Response("Download unavailable", { status: 404 })
  if (!order || !/^[0-9a-f-]{36}$/.test(order)) return unavailable()
  const client = await createClient()
  const { data, error } = await client.rpc("consumer_downloads", { p_order: order })
  if (error || !Array.isArray(data)) return unavailable()
  const asset = data.find(item => item && typeof item === "object" && !Array.isArray(item)
    && item.entitlementId === query.get("asset"))
  if (!asset || typeof asset !== "object" || Array.isArray(asset)
    || typeof asset.organizationId !== "string" || typeof asset.storefrontId !== "string"
    || typeof asset.entitlementId !== "string") return unavailable()
  try {
    const link = await createCommerceDownloadLink({
      organizationId: asset.organizationId, storefrontId: asset.storefrontId,
      orderId: order, entitlementId: asset.entitlementId,
    })
    return new Response(null, { status: 302, headers: { Location: link, "Cache-Control": "private, no-store" } })
  } catch {
    return unavailable()
  }
}
