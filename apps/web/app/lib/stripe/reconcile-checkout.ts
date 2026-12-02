import "server-only"

import { createAdminClient } from "@/app/lib/supabase/admin"
import { stripe } from "@/app/lib/stripe/server"

export async function reconcileCheckoutSession(
  organizationId: string,
  reservationId: string,
): Promise<string> {
  const admin = createAdminClient()

  const { data: reservation, error: reservationError } = await admin
    .from("stripe_checkout_reservations")
    .select("stripe_session_id, status")
    .eq("id", reservationId)
    .eq("organization_id", organizationId)
    .single()

  if (
    reservationError ||
    !reservation ||
    !["pending", "completed"].includes(reservation.status)
  ) {
    throw new Error("Checkout reservation is unavailable")
  }

  if (reservation.stripe_session_id) {
    return reservation.stripe_session_id
  }

  const { data: billing, error: billingError } = await admin
    .from("organization_subscriptions")
    .select("stripe_customer_id")
    .eq("organization_id", organizationId)
    .single()

  if (billingError || !billing?.stripe_customer_id) {
    throw new Error("Unable to verify the Checkout customer")
  }

  let cursor: string | undefined
  let sessionId: string | undefined

  // Bound the work performed by one recovery request.
  for (let page = 0; page < 5; page += 1) {
    const sessions = await stripe.checkout.sessions.list({
      customer: billing.stripe_customer_id,
      limit: 100,
      ...(cursor ? { starting_after: cursor } : {}),
    })

    for (const session of sessions.data) {
      if (
        session.metadata?.reservation_id !== reservationId ||
        session.client_reference_id !== organizationId ||
        session.mode !== "subscription"
      ) {
        continue
      }

      if (sessionId && sessionId !== session.id) {
        throw new Error("Multiple Checkout sessions need support review")
      }

      sessionId = session.id
    }

    if (!sessions.has_more) {
      break
    }

    if (page === 4) {
      throw new Error("Checkout history needs support review before continuing")
    }

    cursor = sessions.data[sessions.data.length - 1]?.id

    if (!cursor) {
      throw new Error("Unable to finish checking Checkout history")
    }
  }

  if (!sessionId) {
    throw new Error(
      "The previous Checkout attempt could not be located. Try again shortly or contact support.",
    )
  }

  const { error: saveError } = await admin
    .from("stripe_checkout_reservations")
    .update({
      stripe_session_id: sessionId,
      updated_at: new Date().toISOString(),
    })
    .eq("id", reservationId)
    .eq("organization_id", organizationId)
    .eq("status", "pending")
    .is("stripe_session_id", null)

  if (saveError) {
    throw new Error("Unable to reconnect the Checkout session")
  }

  // Another request or webhook may have updated the reservation.
  const { data: saved, error: readError } = await admin
    .from("stripe_checkout_reservations")
    .select("stripe_session_id, status")
    .eq("id", reservationId)
    .eq("organization_id", organizationId)
    .single()

  if (
    readError ||
    saved?.stripe_session_id !== sessionId ||
    !["pending", "completed"].includes(saved.status)
  ) {
    throw new Error("Checkout changed. Reload billing before continuing.")
  }

  return sessionId
}
