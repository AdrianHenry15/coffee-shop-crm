import "server-only"

import { createAdminClient } from "@/app/lib/supabase/admin"
import { stripe } from "@/app/lib/stripe/server"
import { STRIPE_PLANS } from "@/app/lib/stripe/plans"

export async function syncStripeSubscription(subscriptionId: string) {
  const subscription = await stripe.subscriptions.retrieve(subscriptionId)

  const customerId =
    typeof subscription.customer === "string"
      ? subscription.customer
      : subscription.customer.id

  const admin = createAdminClient()

  const { data: tracked, error: lookupError } = await admin
    .from("organization_subscriptions")
    .select("organization_id")
    .eq("stripe_customer_id", customerId)
    .eq("stripe_subscription_id", subscription.id)
    .maybeSingle()

  if (lookupError) {
    throw lookupError
  }

  // Other TGS applications share this Stripe account.
  if (!tracked) {
    return
  }

  const priceId = subscription.items.data[0]?.price.id

  const plan =
    STRIPE_PLANS.starter.priceId && priceId === STRIPE_PLANS.starter.priceId
      ? "starter"
      : STRIPE_PLANS.pro.priceId && priceId === STRIPE_PLANS.pro.priceId
        ? "pro"
        : null

  if (!plan || subscription.items.data.length !== 1) {
    throw new Error("Unknown or unsupported Stripe subscription price")
  }

  // PostgreSQL locks the subscription and checks pending changes
  // atomically before deciding which fields may be updated.
  const { error } = await admin.rpc("sync_stripe_subscription", {
    p_customer_id: customerId,
    p_subscription_id: subscription.id,
    p_price_id: priceId,
    p_plan_id: plan,
    p_status: subscription.status,
  })

  if (error) {
    throw error
  }
}
