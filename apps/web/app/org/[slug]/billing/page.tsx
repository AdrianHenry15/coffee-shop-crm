import Link from "next/link"
import { createClient } from "@/app/lib/supabase/server"
import { createAdminClient } from "@/app/lib/supabase/admin"
import { getOrganization } from "@/lib/organizations"
import { createCheckoutSession } from "./actions"
import { createBillingPortalSession } from "./portal-actions"
import { UpgradeButton } from "./upgrade-button"
import { scheduleDowngrade } from "./downgrade-actions"
import { RecoverCheckoutButton } from "./recover-checkout-button"
import { stripe } from "@/app/lib/stripe/server"
import { PartnerAccessDescription } from "@/app/components/crm/partner-access-description"

type BillingPageProps = {
  params: Promise<{ slug: string }>
}

const PLANS = {
  free: {
    name: "Free",
    price: 0,
    description: "Get started with CoffeeShopCRM.",
  },
  starter: {
    name: "Starter",
    price: 24,
    description: "More room to grow your business.",
  },
  pro: {
    name: "Pro",
    price: 59,
    description: "Advanced tools for growing businesses.",
  },
} as const

export default async function BillingPage({ params }: BillingPageProps) {
  const { slug } = await params

  const supabase = await createClient()

  const {
    data: { user },
  } = await supabase.auth.getUser()

  if (!user) {
    return <p>You must be signed in to view billing.</p>
  }

  const organization = await getOrganization(slug)

  const { data: membership } = await supabase
    .from("organization_members")
    .select("role")
    .eq("organization_id", organization.id)
    .eq("user_id", user.id)
    .eq("status", "active")
    .single()

  if (!membership || membership.role !== "owner") {
    return <p>Only organization owners can manage billing.</p>
  }

  const { data: subscriptionAccess, error: subscriptionAccessError } =
    await supabase.rpc("get_organization_subscription_access", {
      org_uuid: organization.id,
    }).maybeSingle()

  if (subscriptionAccessError || !subscriptionAccess) {
    return <p>Unable to verify workspace access.</p>
  }

  const hasPartnerAccess =
    subscriptionAccess.managed_partner_access ||
    subscriptionAccess.legacy_benefit_level !== "standard"

  const admin = createAdminClient()

  const { data: subscription, error } = await admin
    .from("organization_subscriptions")
    .select(
      "plan_id, status, stripe_customer_id, stripe_subscription_id, stripe_subscription_status",
    )
    .eq("organization_id", organization.id)
    .single()

  if (error || !subscription) {
    return <p>Unable to load billing information.</p>
  }

  const { data: pendingCheckout } = await admin
    .from("stripe_checkout_reservations")
    .select("id, stripe_session_id")
    .eq("organization_id", organization.id)
    .eq("status", "pending")
    .maybeSingle()

  const planId =
    subscription.plan_id === "starter" || subscription.plan_id === "pro"
      ? subscription.plan_id
      : "free"

  const plan = PLANS[planId]
  const hasStripeCustomer = Boolean(subscription.stripe_customer_id)
  const isFree = planId === "free"

  const subscriptionStatus =
    subscription.stripe_subscription_status ?? "Not subscribed"

  const stripeStatus = subscription.stripe_subscription_status

  const hasUnresolvedStripeSubscription = [
    "active",
    "trialing",
    "past_due",
    "unpaid",
    "incomplete",
    "paused",
  ].includes(stripeStatus ?? "")

  const isTerminalStripeStatus = ["canceled", "incomplete_expired"].includes(
    stripeStatus ?? "",
  )

  const canStartCheckout =
    !subscriptionAccess.paid_upgrades_blocked &&
    isFree &&
    !hasUnresolvedStripeSubscription &&
    (!subscription.stripe_subscription_id || isTerminalStripeStatus)

  let cancellationLabel: string | null = null
  let cancellationScheduled = false
  let cancellationStatusChecked = false

  if (subscription.stripe_subscription_id && !isFree) {
    try {
      const liveSubscription = await stripe.subscriptions.retrieve(
        subscription.stripe_subscription_id,
      )

      cancellationStatusChecked = true
      cancellationScheduled =
        liveSubscription.cancel_at_period_end ||
        Boolean(liveSubscription.cancel_at)

      if (cancellationScheduled) {
        cancellationLabel = liveSubscription.cancel_at
          ? `Cancels on ${new Date(
              liveSubscription.cancel_at * 1000,
            ).toLocaleDateString("en-US", {
              year: "numeric",
              month: "long",
              day: "numeric",
            })}`
          : "Cancels at period end"
      }
    } catch (error) {
      console.error("Unable to retrieve Stripe cancellation status:", error)
    }
  }

  const { data: pendingUpgrade, error: pendingUpgradeError } =
    subscription.stripe_subscription_id && hasStripeCustomer
      ? await admin
          .from("stripe_subscription_changes")
          .select("id")
          .eq("organization_id", organization.id)
          .eq("stripe_subscription_id", subscription.stripe_subscription_id)
          .eq("change_type", "upgrade")
          .in("status", ["pending", "awaiting_payment"])
          .maybeSingle()
      : { data: null, error: null }

  const { data: downgrade, error: downgradeError } = planId === "pro" && subscription.stripe_subscription_id
    ? await admin.from("stripe_subscription_changes")
        .select("status, effective_at").eq("organization_id", organization.id)
        .eq("stripe_subscription_id", subscription.stripe_subscription_id)
        .eq("change_type", "downgrade").in("status", ["pending", "scheduled"]).maybeSingle()
    : { data: null, error: null }

  const canUpgradeToPro =
    !subscriptionAccess.paid_upgrades_blocked &&
    !pendingUpgrade &&
    !pendingUpgradeError &&
    planId === "starter" &&
    stripeStatus === "active" &&
    !cancellationLabel &&
    Boolean(
      subscription.stripe_subscription_id && subscription.stripe_customer_id,
    ) &&
    cancellationStatusChecked &&
    !cancellationScheduled

  let canRecoverCheckout = Boolean(
    pendingCheckout && !pendingCheckout.stripe_session_id,
  )

  if (pendingCheckout?.stripe_session_id) {
    try {
      const session = await stripe.checkout.sessions.retrieve(
        pendingCheckout.stripe_session_id,
      )

      canRecoverCheckout =
        session.status === "complete" && session.payment_status === "paid"
    } catch (error) {
      console.error("Unable to check pending Checkout:", error)
    }
  }

  return (
    <div className="mx-auto max-w-5xl space-y-8 text-foreground">
      <header className="space-y-2">
        <Link
          href={`/org/${slug}/settings#subscription-billing`}
          className="inline-block text-sm font-medium text-primary underline underline-offset-4">
          Back to subscription settings
        </Link>
        <h1 className="text-3xl font-semibold tracking-tight">
          Billing & Subscription
        </h1>

        <p className="text-sm text-muted">
          Manage your CoffeeShopCRM plan and billing information.
        </p>
      </header>

      <section className="rounded-2xl border border-border bg-surface p-6 shadow-sm">
        {hasPartnerAccess ? (
          <div className="space-y-4">
            <div className="space-y-2">
              <p className="text-sm font-medium text-muted">Current access</p>
              <h2 className="text-2xl font-semibold text-foreground">Partner</h2>
              <PartnerAccessDescription access={subscriptionAccess} />
            </div>

            <div className="space-y-1 border-t border-border pt-4">
              <h3 className="font-medium text-foreground">
                {subscription.stripe_subscription_id
                  ? "Separate Stripe subscription"
                  : "CRM subscription"}
              </h3>
              {(!isFree || !subscription.stripe_subscription_id) && (
                <p className="text-sm text-muted">Plan: {plan.name}</p>
              )}
              <p className="text-sm text-muted">
                {cancellationLabel ??
                  (stripeStatus
                    ? `Status: ${stripeStatus.replaceAll("_", " ")}`
                    : subscription.stripe_subscription_id
                      ? "Status unavailable"
                      : `Status: ${subscription.status.replaceAll("_", " ")}`)}
              </p>
            </div>
          </div>
        ) : (
          <div className="flex flex-wrap items-start justify-between gap-4">
            <div className="space-y-2">
              <p className="text-sm font-medium text-muted">Current plan</p>

              <h2 className="text-2xl font-semibold text-foreground">
                {plan.name}
              </h2>

              <p className="text-sm text-muted">{plan.description}</p>
              <PartnerAccessDescription access={subscriptionAccess} />
            </div>

            <div className="text-right">
              <p className="text-3xl font-semibold text-foreground">
                ${plan.price}
                <span className="text-sm font-normal text-muted">/month</span>
              </p>

              <span className="mt-2 inline-block rounded-full bg-surface-secondary px-3 py-1 text-xs font-medium text-foreground">
                {isFree && hasUnresolvedStripeSubscription
                  ? "Subscription sync needed"
                  : isFree
                    ? "Free plan"
                    : (cancellationLabel ?? subscriptionStatus)}
              </span>
            </div>
          </div>
        )}

        {isFree && hasStripeCustomer && canRecoverCheckout && (
          <div className="mt-6 border-t border-border pt-6">
            <p className="mb-3 text-sm text-muted">
              Check a previous Checkout attempt and recover a confirmed payment.
            </p>

            <RecoverCheckoutButton slug={slug} />
          </div>
        )}

        {hasStripeCustomer && (
          <div className="mt-6 border-t border-border pt-6">
            <form action={createBillingPortalSession.bind(null, slug)}>
              <button
                type="submit"
                className="rounded-lg bg-primary px-5 py-2.5 text-sm font-medium text-primary-foreground transition hover:bg-primary/90">
                {hasPartnerAccess ? "Manage Stripe Billing" : "Manage Billing"}
              </button>
            </form>

            <p className="mt-2 text-xs text-muted">
              Securely manage payment methods, invoices, and subscription
              cancellation through Stripe.
            </p>
          </div>
        )}
      </section>

      {downgrade?.status === "scheduled" && downgrade.effective_at && (
        <section className="space-y-2 rounded-xl border p-5">
          <h2 className="text-xl font-semibold">Starter scheduled</h2>
          <p>Pro access continues until {new Date(downgrade.effective_at).toUTCString()}.
            Starter will then cost $24 per month.</p>
        </section>
      )}
      {planId === "pro" && stripeStatus === "active" && cancellationStatusChecked &&
        !cancellationScheduled && !subscriptionAccess.paid_upgrades_blocked &&
        !downgradeError && downgrade?.status !== "scheduled" && (
          <details className="space-y-3 rounded-xl border p-5">
            <summary className="cursor-pointer font-semibold">Review downgrade to Starter</summary>
            <p>At your next renewal, Starter costs $24 per month. You keep Pro until then.
              Existing records stay intact. Starter limits apply to new resources.</p>
            <form action={scheduleDowngrade.bind(null, slug)}>
              <button className="rounded-lg bg-primary px-4 py-2 text-primary-foreground">
                {downgrade ? "Retry scheduling" : "Schedule downgrade"}
              </button>
            </form>
          </details>
        )}

      {pendingUpgrade && (
        <section className="space-y-3">
          <h2 className="text-xl font-semibold">Existing Stripe upgrade</h2>
          <p className="text-sm text-muted">Check the status of a previously requested upgrade.</p>
          <UpgradeButton slug={slug} enabled recoverOnly />
        </section>
      )}

      {canUpgradeToPro && (
        <section className="space-y-4">
          <div>
            <h2 className="text-xl font-semibold">Upgrade your plan</h2>
            <p className="text-sm text-muted">
              Upgrade from Starter to Pro.
            </p>
          </div>

          <div className="max-w-md rounded-2xl border border-primary bg-surface p-6 shadow-sm">
            <h3 className="text-xl font-semibold">Pro</h3>

            <p className="mt-3 text-3xl font-semibold">
              $59
              <span className="text-sm font-normal text-muted">/month</span>
            </p>

            <p className="mt-3 text-sm text-muted">
              Advanced tools for growing businesses.
            </p>

            <div className="mt-6">
              <UpgradeButton slug={slug} enabled={canUpgradeToPro} />
            </div>
          </div>
        </section>
      )}

      {canStartCheckout && (
        <section className="space-y-4">
          <div>
            <h2 className="text-xl font-semibold">Upgrade your plan</h2>

            <p className="text-sm text-muted">
              Choose the plan that fits your business.
            </p>
          </div>

          <div className="grid gap-4 md:grid-cols-2">
            <div className="rounded-2xl border border-border bg-surface p-6 shadow-sm">
              <h3 className="text-xl font-semibold">Starter</h3>

              <p className="mt-3 text-3xl font-semibold">
                $24
                <span className="text-sm font-normal text-muted">
                  /month
                </span>
              </p>

              <p className="mt-3 text-sm text-muted">
                More room to grow your business.
              </p>

              <form
                action={createCheckoutSession.bind(null, slug, "starter")}
                className="mt-6">
                <button
                  type="submit"
                  className="w-full rounded-lg bg-primary px-4 py-2.5 text-sm font-medium text-primary-foreground transition hover:bg-primary/90">
                  Choose Starter
                </button>
              </form>
            </div>

            <div className="rounded-2xl border border-primary bg-surface p-6 shadow-sm">
              <h3 className="text-xl font-semibold">Pro</h3>

              <p className="mt-3 text-3xl font-semibold">
                $59
                <span className="text-sm font-normal text-muted">
                  /month
                </span>
              </p>

              <p className="mt-3 text-sm text-muted">
                Advanced tools for growing businesses.
              </p>

              <form
                action={createCheckoutSession.bind(null, slug, "pro")}
                className="mt-6">
                <button
                  type="submit"
                  className="w-full rounded-lg bg-primary px-4 py-2.5 text-sm font-medium text-primary-foreground transition hover:bg-primary/90">
                  Choose Pro
                </button>
              </form>
            </div>
          </div>
        </section>
      )}
    </div>
  )
}
