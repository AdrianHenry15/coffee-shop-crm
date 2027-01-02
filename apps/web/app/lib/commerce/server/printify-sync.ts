import "server-only"

import { createClient } from "../../supabase/server"
import { createAdminClient } from "../../supabase/admin"
import { verifiedPrintifyOrder } from "../providers/printify-order"

function printifyShopTokens(organizationId: string | undefined) {
  if (process.env.COMMERCE_PRINTIFY_READ_ENABLED !== "true" ||
    (process.env.COMMERCE_PAYMENT_ENVIRONMENT ?? "test") !== "test" || !organizationId) return {}

  const configured = process.env.COMMERCE_PRINTIFY_READ_ACCOUNTS_JSON
  if (configured) {
    try {
      const accounts = JSON.parse(configured)
      const shops = accounts && Object.hasOwn(accounts, organizationId) ? accounts[organizationId] : null
      return Object.fromEntries(Object.entries(shops ?? {}).filter(([shop, token]) =>
        /^[0-9]{1,18}$/.test(shop) && typeof token === "string" && token.trim().length > 0)) as Record<string, string>
    } catch {
      return {}
    }
  }

  const token = process.env.COMMERCE_PRINTIFY_READ_TOKEN
  const shopRef = process.env.COMMERCE_PRINTIFY_USD_SHOP_ID
  if (!token || !shopRef || organizationId !== process.env.COMMERCE_CHECKOUT_ORGANIZATION_ID ||
    !/^[0-9]{1,18}$/.test(shopRef)) return {}
  return { [shopRef]: token }
}

export function configuredPrintifyShops(organizationId: string | undefined) {
  return Object.keys(printifyShopTokens(organizationId))
}

export async function synchronizePrintifyOrder(slug: string, fulfillmentId: string, orderRef: string) {
  if (!/^[a-zA-Z0-9_-]{1,100}$/.test(orderRef)) return false

  const client = await createClient()
  const { data, error } = await client.rpc("commerce_fulfillment_action", {
    p_slug: slug, p_id: fulfillmentId, p_action: "printify-sync", p_data: {},
  })
  if (error || !data || typeof data !== "object" || Array.isArray(data) || typeof data.organizationId !== "string") return false
  const shopRef = data.shopId
  if (typeof shopRef !== "string" || !/^[0-9]{1,18}$/.test(shopRef)) return false
  const token = printifyShopTokens(data.organizationId)[shopRef]
  if (!token) return false
  const order = data.order
  if (!order || typeof order !== "object" || Array.isArray(order) || !Array.isArray(order.line_items)) return false
  const line = order.line_items[0]
  if (!line || typeof line !== "object" || Array.isArray(line) || typeof line.product_id !== "string" ||
    typeof line.variant_id !== "number" || typeof line.quantity !== "number") return false

  try {
    const response = await fetch("https://api.printify.com/v1/shops/" + shopRef + "/orders/" + orderRef + ".json", {
      headers: { Authorization: "Bearer " + token },
      cache: "no-store",
      redirect: "error",
      signal: AbortSignal.timeout(8000),
    })
    if (!response.ok) return false
    const verified = verifiedPrintifyOrder(await response.json(), {
      id: line.product_id, variant: line.variant_id, quantity: line.quantity, fulfillmentId, shopRef, orderRef,
    })
    if (!verified) return false
    const result = await createAdminClient().rpc("commerce_record_printify_settlement", {
      p_fulfillment_id: fulfillmentId,
      p_organization_id: data.organizationId,
      p_shop_ref: shopRef,
      p_order_ref: orderRef,
      p_cents: verified.cents,
      p_data: verified.tracking,
    })
    return !result.error
  } catch {
    return false
  }
}
