"use server"

import { revalidatePath } from "next/cache"

import { createClient } from "@/app/lib/supabase/server"
import { createAdminClient } from "@/app/lib/supabase/admin"
import { completeStripeCheckout } from "@/app/lib/stripe/complete-checkout"
import { getOrganization } from "@/lib/organizations"
import { reconcileCheckoutSession } from "@/app/lib/stripe/reconcile-checkout"
import { stripe } from "@/app/lib/stripe/server"

export async function recoverCheckout(slug: string) {
  const supabase = await createClient()

  const {
    data: { user },
    error: authError,
  } = await supabase.auth.getUser()

  if (authError || !user) {
    throw new Error("Authentication required")
  }

  const organization = await getOrganization(slug)

  const { data: membership, error: membershipError } = await supabase
    .from("organization_members")
    .select("role")
    .eq("organization_id", organization.id)
    .eq("user_id", user.id)
    .eq("status", "active")
    .single()

  if (membershipError || membership?.role !== "owner") {
    throw new Error("Only organization owners can recover billing")
  }

  const admin = createAdminClient()

  const { data: reservation, error: reservationError } = await admin
    .from("stripe_checkout_reservations")
    .select("id, stripe_session_id")
    .eq("organization_id", organization.id)
    .eq("status", "pending")
    .maybeSingle()

  if (reservationError) {
    throw new Error("Unable to find pending Checkout")
  }

  if (!reservation) {
    throw new Error("No pending Checkout reservation found")
  }

  try {
    const sessionId =
      reservation.stripe_session_id ??
      (await reconcileCheckoutSession(organization.id, reservation.id))

    const session = await stripe.checkout.sessions.retrieve(sessionId)

    if (session.status === "open") {
      revalidatePath(`/org/${slug}/billing`)

      return {
        success: false,
        message:
          "Your previous Checkout is still open. Choose its plan again to resume payment.",
      }
    }

    if (session.status === "expired") {
      const { data: released, error: releaseError } = await admin
        .from("stripe_checkout_reservations")
        .update({
          status: "expired",
          updated_at: new Date().toISOString(),
        })
        .eq("id", reservation.id)
        .eq("organization_id", organization.id)
        .eq("stripe_session_id", sessionId)
        .eq("status", "pending")
        .select("id")
        .maybeSingle()

      if (releaseError || !released) {
        return {
          success: false,
          message:
            "Checkout changed while checking it. Reload billing and try again.",
        }
      }

      revalidatePath(`/org/${slug}/billing`)

      return {
        success: true,
        message:
          "Your previous Checkout expired. You can now choose a plan again.",
      }
    }

    if (session.status !== "complete" || session.payment_status !== "paid") {
      return {
        success: false,
        message: "Payment is not confirmed yet. Wait before checking again.",
      }
    }

    await completeStripeCheckout(sessionId)

    revalidatePath(`/org/${slug}`, "layout")

    return {
      success: true,
      message: "Your paid subscription was recovered.",
    }
  } catch {
    console.error("Unable to reconcile or recover Checkout.")

    return {
      success: false,
      message:
        "Unable to confirm the previous Checkout. Try again shortly. If this persists, contact support before starting another payment.",
    }
  }
}
