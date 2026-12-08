import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { createRequire } from "node:module"
import { test } from "node:test"
import { renderToStaticMarkup } from "react-dom/server"
import ts from "typescript"

const loadDependency = createRequire(import.meta.url)

// Render the app's TSX with its existing compiler and stub the I/O imports.
function loadAppModule(file, mocks = {}) {
  const source = readFileSync(new URL(`../app/${file}`, import.meta.url), "utf8")
  const { outputText } = ts.transpileModule(source, {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      jsx: ts.JsxEmit.ReactJSX,
    },
  })
  const output = { exports: {} }
  const resolve = (name) =>
    Object.hasOwn(mocks, name) ? mocks[name] : loadDependency(name)

  new Function("require", "exports", "module", outputText)(
    resolve,
    output.exports,
    output,
  )
  return output.exports
}

const organizationId = "55555555-0000-4000-8000-000000000005"
const userId = "55555555-0000-4000-8000-000000000006"
const freeSubscription = {
  plan_id: "free",
  status: "active",
  stripe_customer_id: null,
  stripe_subscription_id: null,
  stripe_subscription_status: null,
}
const starterSubscription = {
  plan_id: "starter",
  status: "active",
  stripe_customer_id: "cus_synthetic",
  stripe_subscription_id: "sub_synthetic",
  stripe_subscription_status: "active",
}

function fixture({
  role = "owner",
  hasPartnerAccess = true,
  subscription = freeSubscription,
} = {}) {
  const calls = []

  function query(data) {
    return {
      select() {
        return this
      },
      eq() {
        return this
      },
      single: async () => ({ data }),
      maybeSingle: async () => ({ data }),
    }
  }

  const mocks = {
    "@/app/lib/supabase/server": {
      createClient: async () => ({
        auth: { getUser: async () => ({ data: { user: { id: userId } } }) },
        from: (table) => {
          assert.equal(table, "organization_members")
          return query({ role })
        },
        rpc: async (name, params) => {
          assert.equal(name, "has_organization_crm_partner_access")
          assert.deepEqual(params, { org_uuid: organizationId })
          calls.push("partner")
          return { data: hasPartnerAccess }
        },
      }),
    },
    "@/app/lib/supabase/admin": {
      createAdminClient: () => {
        calls.push("billing")
        return {
          from: (table) => {
            if (table === "organization_subscriptions") return query(subscription)
            assert.equal(table, "stripe_checkout_reservations")
            return query(null)
          },
        }
      },
    },
    "@/lib/organizations": {
      getOrganization: async () => ({ id: organizationId }),
    },
    "@/app/lib/stripe/server": {
      stripe: {
        subscriptions: {
          retrieve: async (subscriptionId) => {
            assert.equal(
              subscriptionId,
              starterSubscription.stripe_subscription_id,
            )
            calls.push("stripe-read")
            return { cancel_at_period_end: false, cancel_at: null }
          },
        },
      },
    },
    "./actions": { createCheckoutSession: async () => {} },
    "./portal-actions": { createBillingPortalSession: async () => {} },
    "./upgrade-button": { UpgradeButton: () => null },
    "./recover-checkout-button": { RecoverCheckoutButton: () => null },
  }

  return { calls, mocks }
}

async function renderBilling(options) {
  const { calls, mocks } = fixture(options)
  const { default: BillingPage } = loadAppModule(
    "org/[slug]/billing/page.tsx",
    mocks,
  )
  const view = await BillingPage({
    params: Promise.resolve({ slug: "synthetic" }),
  })
  return { markup: renderToStaticMarkup(view), calls }
}

test("subscription settings display Partner and effective usage", () => {
  const { OrganizationSubscription } = loadAppModule(
    "components/crm/organization-subscription.tsx",
  )
  const usage = [
    {
      plan_id: "free",
      plan_name: "Free",
      subscription_status: "active",
      resource: "members",
      used: 3,
      resource_limit: 10,
    },
  ]

  const partner = renderToStaticMarkup(
    OrganizationSubscription({ usage, hasPartnerAccess: true }),
  )
  const standard = renderToStaticMarkup(
    OrganizationSubscription({ usage, hasPartnerAccess: false }),
  )

  assert.match(partner, />Partner</)
  assert.match(partner, /Managed by Third Generation Studios/)
  assert.match(partner, /3 \/ 10/)
  assert.doesNotMatch(partner, />Free</)
  assert.match(standard, />Free</)
  assert.match(standard, />active</)
})

test("Partner billing omits prices and purchase controls", async () => {
  const { markup } = await renderBilling()

  assert.match(markup, />Partner</)
  assert.match(markup, /Managed by Third Generation Studios/)
  assert.doesNotMatch(
    markup,
    /Choose Starter|Choose Pro|\$0|\/month|Manage Stripe Billing/,
  )
})

test("Partner and a paid Stripe subscription retain separate billing", async () => {
  const { markup, calls } = await renderBilling({ subscription: starterSubscription })

  assert.match(markup, /Separate Stripe subscription/)
  assert.match(markup, /Plan: Starter/)
  assert.match(markup, /Status: active/)
  assert.match(markup, /Manage Stripe Billing/)
  assert.doesNotMatch(markup, /Upgrade your plan|\/month/)
  assert.deepEqual(calls, ["partner", "billing", "stripe-read"])
})

test("a past-due Stripe subscription is reported separately from Partner access", async () => {
  const { markup } = await renderBilling({
    subscription: {
      ...starterSubscription,
      status: "past_due",
      stripe_subscription_status: "past_due",
    },
  })

  assert.match(markup, />Partner</)
  assert.match(markup, /Managed by Third Generation Studios/)
  assert.match(markup, /Status: past due/)
  assert.match(markup, /Manage Stripe Billing/)
  assert.doesNotMatch(markup, /Choose Starter|Choose Pro|Upgrade your plan/)
})

test("standard Free billing still offers Starter and Pro", async () => {
  const { markup } = await renderBilling({ hasPartnerAccess: false })

  assert.match(markup, /Choose Starter/)
  assert.match(markup, /Choose Pro/)
})

test("a workspace admin receives no owner billing details", async () => {
  const { markup, calls } = await renderBilling({ role: "admin" })

  assert.match(markup, /Only organization owners can manage billing/)
  assert.deepEqual(calls, [])
})

test("a stale Checkout action checks Partner access before privileged reads or Stripe", async () => {
  const { calls, mocks } = fixture()
  const { createCheckoutSession } = loadAppModule("org/[slug]/billing/actions.ts", {
    ...mocks,
    "next/navigation": { redirect: () => assert.fail("Unexpected redirect") },
    "@/app/lib/stripe/plans": {
      STRIPE_PLANS: { starter: { priceId: "price_synthetic" } },
    },
    "@/app/lib/stripe/reconcile-checkout": {},
  })

  await assert.rejects(
    createCheckoutSession("synthetic", "starter"),
    /Third Generation Studios manages/,
  )
  assert.deepEqual(calls, ["partner"])
})
