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

  if (subscription.status === "active" && plan === "starter") {
    const { data: change, error: changeError } = await admin.from("stripe_subscription_changes")
      .select("id, stripe_schedule_id, effective_at")
      .eq("organization_id", tracked.organization_id)
      .eq("stripe_subscription_id", subscription.id)
      .eq("change_type", "downgrade").eq("status", "scheduled").maybeSingle()
    if (changeError) throw changeError
    if (change) {
      const item = subscription.items.data[0]
      if (!change.stripe_schedule_id || !change.effective_at || item.quantity !== 1 ||
          item.current_period_start * 1000 < Date.parse(change.effective_at)) {
        throw new Error("Downgrade has not reached its verified renewal")
      }
      const schedule = await stripe.subscriptionSchedules.retrieve(change.stripe_schedule_id)
      if (schedule.customer !== customerId ||
          (schedule.subscription !== subscription.id && schedule.released_subscription !== subscription.id) ||
          schedule.metadata?.coffeeshop_downgrade_change_id !== change.id ||
          !schedule.phases.some(phase => phase.start_date * 1000 === Date.parse(change.effective_at!) &&
            phase.items.length === 1 && phase.items[0].price === priceId)) {
        throw new Error("Downgrade schedule mismatch")
      }
      const { error } = await admin.rpc("complete_stripe_subscription_downgrade", {
        p_change_id: change.id, p_customer_id: customerId, p_subscription_id: subscription.id,
        p_schedule_id: schedule.id, p_price_id: priceId,
        p_period_start: new Date(item.current_period_start * 1000).toISOString(),
      })
      if (error) throw error
    }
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
