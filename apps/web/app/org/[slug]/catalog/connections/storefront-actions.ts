"use server"

import { revalidatePath } from "next/cache"
import { getCatalogAccess } from "@/app/lib/catalog/access"
import { isCommerceUuid } from "@/app/lib/commerce/validation"

export async function manageStorefrontConnection(slug: string, connection: string, action: string, form: FormData) {
  if (!isCommerceUuid(connection) ||
    !["configure", "read-rotate", "read-revoke", "checkout-rotate", "checkout-revoke"].includes(action)) {
    return { error: "Choose a valid website connection and action." }
  }
  const storefront = form.get("storefront")
  const brand = form.get("brand")
  if (action === "configure" && (!isCommerceUuid(storefront) || typeof brand !== "string" || !brand.trim() || brand.length > 200)) {
    return { error: "Choose a storefront and enter the brand used by its published variants." }
  }
  const { supabase, canManage } = await getCatalogAccess(slug)
  if (!canManage) return { error: "Only workspace owners and admins can change storefront access." }

  const { data, error } = await supabase.rpc("commerce_manage_website_connection", {
    p_slug: slug, p_action: action, p_data: {
      connection, storefront: typeof storefront === "string" ? storefront : undefined,
      brand: typeof brand === "string" ? brand.trim() : undefined,
    },
  })
  if (error) {
    const messages = [
      "Storefront unavailable",
      "Choose a storefront and brand first",
      "An operator must approve the Stripe test account and return URLs first",
    ]
    return { error: messages.includes(error.message) ? error.message : "Unable to update website access. Confirm the connection still belongs to this workspace." }
  }
  revalidatePath(`/org/${slug}/catalog/connections`)
  revalidatePath(`/org/${slug}/commerce`)
  const credential = data && typeof data === "object" && !Array.isArray(data) && typeof data.credential === "string"
    ? data.credential : undefined
  return { credential }
}
