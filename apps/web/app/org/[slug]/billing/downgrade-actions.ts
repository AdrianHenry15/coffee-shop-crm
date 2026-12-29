"use server"

import { revalidatePath } from "next/cache"
import { redirect } from "next/navigation"
import { createAdminClient } from "@/app/lib/supabase/admin"
import { createClient } from "@/app/lib/supabase/server"
import { stripe } from "@/app/lib/stripe/server"
import { STRIPE_PLANS } from "@/app/lib/stripe/plans"
import { getOrganization } from "@/lib/organizations"

export async function scheduleDowngrade(slug: string) {
  const client = await createClient()
  const { data: { user } } = await client.auth.getUser()
  if (!user) redirect("/login")

  const organization = await getOrganization(slug)
  const { data: member } = await client.from("organization_members")
    .select("role").eq("organization_id", organization.id)
    .eq("user_id", user.id).eq("status", "active").single()
  // Recheck the current role even when the form came from an older owner tab.
  if (member?.role !== "owner") redirect(`/org/${slug}/billing`)

  const { data: access, error: accessError } = await client
    .rpc("get_organization_subscription_access", { org_uuid: organization.id }).single()
  if (accessError || !access || access.paid_upgrades_blocked) {
    throw new Error("This workspace cannot change its paid plan")
  }

  const admin = createAdminClient()
  const { data: billing } = await admin.from("organization_subscriptions")
    .select("plan_id, status, stripe_subscription_id, stripe_customer_id, stripe_subscription_status")
    .eq("organization_id", organization.id).single()
  if (!billing?.stripe_subscription_id || !billing.stripe_customer_id ||
      billing.plan_id !== "pro" || billing.status !== "active" ||
      billing.stripe_subscription_status !== "active") {
    throw new Error("An active Pro subscription is required")
  }

  const path = `/org/${slug}/billing`
  const { data: change, error } = await admin.from("stripe_subscription_changes")
    .select("id, status, change_type, stripe_subscription_id, effective_at, stripe_schedule_id")
    .eq("organization_id", organization.id)
    .in("status", ["pending", "awaiting_payment", "scheduled"]).maybeSingle()
  if (error) throw error
  if (change && (change.change_type !== "downgrade" ||
      change.stripe_subscription_id !== billing.stripe_subscription_id)) {
    throw new Error("Another change is in progress")
  }
  if (change?.status === "scheduled") {
    revalidatePath(path)
    return
  }

  const subscription = await stripe.subscriptions.retrieve(billing.stripe_subscription_id)
  const item = subscription.items.data[0]
  const starter = STRIPE_PLANS.starter.priceId
  const pro = STRIPE_PLANS.pro.priceId
  const renewal = new Date(item.current_period_end * 1000).toISOString()
  if (!starter || !pro || starter === pro || subscription.customer !== billing.stripe_customer_id ||
      subscription.status !== "active" || subscription.cancel_at || subscription.cancel_at_period_end ||
      subscription.pending_update || subscription.items.data.length !== 1 ||
      item.price.id !== pro || item.quantity !== 1 ||
      (!change && subscription.schedule) ||
      (change && Date.parse(change.effective_at ?? "") !== Date.parse(renewal))) {
    throw new Error("This subscription requires billing review")
  }

  // The unique open-change index reserves the operation before contacting Stripe.
  let id = change?.id
  if (!id) {
    const { data, error: insertError } = await admin.from("stripe_subscription_changes")
      .insert({
        organization_id: organization.id, stripe_subscription_id: subscription.id,
        from_plan_id: "pro", to_plan_id: "starter", change_type: "downgrade",
        effective_at: renewal, status: "pending",
      }).select("id").single()
    if (insertError?.code === "23505") {
      revalidatePath(path)
      return
    }
    if (insertError) throw insertError
    id = data.id
  }

  const schedule = await stripe.subscriptionSchedules.create(
    { from_subscription: subscription.id }, { idempotencyKey: `downgrade-create-${id}` },
  )
  if (schedule.subscription !== subscription.id || !schedule.current_phase ||
      (change?.stripe_schedule_id && change.stripe_schedule_id !== schedule.id)) {
    throw new Error("Unable to verify the subscription schedule")
  }
  const updated = await stripe.subscriptionSchedules.update(schedule.id, {
    end_behavior: "release",
    proration_behavior: "none",
    metadata: { coffeeshop_downgrade_change_id: id },
    phases: [
      { start_date: schedule.current_phase.start_date, end_date: item.current_period_end,
        items: [{ price: pro, quantity: 1 }], proration_behavior: "none" },
      { start_date: item.current_period_end, duration: { interval: "month", interval_count: 1 },
        items: [{ price: starter, quantity: 1 }], proration_behavior: "none" },
    ],
  }, { idempotencyKey: `downgrade-update-${id}` })

  if (updated.status !== "active" || updated.phases[1]?.start_date !== item.current_period_end ||
      updated.phases[1].items[0]?.price !== starter) {
    throw new Error("Unable to verify the renewal phase")
  }
  const { error: saveError } = await admin.from("stripe_subscription_changes")
    .update({ status: "scheduled", stripe_schedule_id: schedule.id, updated_at: new Date().toISOString() })
    .eq("id", id).eq("status", "pending")
  if (saveError) throw saveError
  revalidatePath(path)
}
