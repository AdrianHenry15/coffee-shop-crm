import "server-only"

import { createAdminClient } from "../../supabase/admin"
import type { CommerceCheckoutScope } from "./checkout-auth"

export async function consumeCheckoutAttempt(
  scope: CommerceCheckoutScope,
): Promise<boolean> {
  const admin = createAdminClient()

  const { data, error } = await admin.rpc(
    "commerce_consume_checkout_attempt",
    {
      p_organization_id: scope.organizationId,
      p_storefront_id: scope.storefrontId,
    },
  )

  if (error || typeof data !== "boolean") {
    throw new Error("Checkout rate limiter unavailable")
  }

  return data
}
