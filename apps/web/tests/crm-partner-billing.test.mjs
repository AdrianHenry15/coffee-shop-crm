import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { createRequire } from "node:module"
import { test } from "node:test"
import { renderToStaticMarkup } from "react-dom/server"
import ts from "typescript"

const loadDependency = createRequire(import.meta.url)

// Render the app's TSX with its existing compiler and stub the I/O imports.
function loadAppModule(file, mocks = {}) {
  const source = readFileSync(
    new URL(`../app/${file}`, import.meta.url),
    "utf8",
  )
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
const standardAccess = {
  managed_partner_access: false,
  legacy_benefit_level: "standard",
  paid_upgrades_blocked: false,
  capacity_available: true,
  catalog_templates: 5,
  catalog_versions_per_template: 20,
  catalog_items: 25,
  catalog_image_slots: 20,
  catalog_sections_per_item: 30,
}
const { PartnerAccessDescription } = loadAppModule(
  "components/crm/partner-access-description.tsx",
)

function fixture({
  role = "owner",
  hasPartnerAccess = true,
  subscription = freeSubscription,
  upgradeBlocked = hasPartnerAccess,
  legacyBenefit = "standard",
  accessError = null,
  existingChange = null,
  reservationError = null,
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
      in() {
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
        rpc: (name, params) => {
          assert.deepEqual(params, { org_uuid: organizationId })
          if (name === "get_organization_subscription_access") {
            calls.push("access")
            return {
              maybeSingle: async () => ({
                data: {
                  ...standardAccess,
                  managed_partner_access: hasPartnerAccess,
                  legacy_benefit_level: legacyBenefit,
                  paid_upgrades_blocked: upgradeBlocked,
                },
                error: accessError,
              }),
            }
          }
          if (name === "has_organization_crm_partner_access") {
            calls.push("partner")
            return Promise.resolve({ data: hasPartnerAccess })
          }
          assert.equal(name, "crm_partner_blocks_paid_upgrade")
          calls.push("upgrade-policy")
          return Promise.resolve({ data: upgradeBlocked })
        },
      }),
    },
    "@/app/lib/supabase/admin": {
      createAdminClient: () => {
        calls.push("billing")
        return {
          from: (table) => {
            if (table === "organization_subscriptions")
              return query(subscription)
            if (table === "stripe_subscription_changes") {
              return {
                ...query(existingChange),
                insert() {
                  calls.push("reserve-upgrade")
                  return {
                    select: () => ({
                      single: async () => ({
                        data: null,
                        error: reservationError,
                      }),
                    }),
                  }
                },
              }
            }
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
            return {
              id: subscriptionId,
              customer: starterSubscription.stripe_customer_id,
              status: "active",
              items: { data: [{ price: { id: "price_starter_synthetic" } }] },
              cancel_at_period_end: false,
              cancel_at: null,
            }
          },
          update: () => assert.fail("Unexpected Stripe charge attempt"),
        },
      },
    },
    "./actions": { createCheckoutSession: async () => {} },
    "./portal-actions": { createBillingPortalSession: async () => {} },
    "./downgrade-actions": { scheduleDowngrade: async () => {} },
    "./upgrade-button": { UpgradeButton: () => null },
    "./recover-checkout-button": { RecoverCheckoutButton: () => null },
    "@/app/components/crm/partner-access-description": {
      PartnerAccessDescription,
    },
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
    { "./partner-access-description": { PartnerAccessDescription } },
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
    OrganizationSubscription({
      usage,
      access: {
        ...standardAccess,
        managed_partner_access: true,
        paid_upgrades_blocked: true,
        catalog_image_slots: 1001,
      },
    }),
  )
  const standard = renderToStaticMarkup(
    OrganizationSubscription({ usage, access: standardAccess }),
  )

  assert.match(partner, />Partner</)
  assert.match(partner, /at no additional CRM subscription charge/)
  assert.match(partner, /3 \/ 10/)
  assert.match(partner, /CRM subscription: Free \(active\)/)
  assert.match(partner, /Image slots<\/dt><dd[^>]*>1,001</)
  assert.match(standard, /Versions per template<\/dt><dd[^>]*>20</)
  assert.match(standard, />Free</)
  assert.match(standard, />active</)
})

test("settings preserve unlimited allowances and distinguish Legacy Partner+ from Managed Partner", () => {
  const { OrganizationSubscription } = loadAppModule(
    "components/crm/organization-subscription.tsx",
    { "./partner-access-description": { PartnerAccessDescription } },
  )
  const usage = [
    {
      plan_id: "pro",
      plan_name: "Pro",
      subscription_status: "active",
      resource: "customers",
      used: 3671,
      resource_limit: null,
    },
  ]

  const legacy = renderToStaticMarkup(
    OrganizationSubscription({
      usage,
      access: { ...standardAccess, legacy_benefit_level: "partner_plus" },
    }),
  )
  assert.match(legacy, />Partner</)
  assert.match(legacy, /CRM subscription: Pro \(active\)/)
  assert.match(legacy, /Legacy Partner\+ capacity benefits apply/)
  assert.match(legacy, /3,671 \/ Unlimited/)
  assert.doesNotMatch(legacy, /additional CRM subscription charge/)

  const inactive = renderToStaticMarkup(
    OrganizationSubscription({
      usage: [{ ...usage[0], subscription_status: "past_due" }],
      access: { ...standardAccess, capacity_available: false },
    }),
  )
  assert.match(inactive, /Resource capacity is unavailable/)
  assert.doesNotMatch(inactive, /Catalog limits|Unlimited/)
})

test("Partner billing omits prices and purchase controls", async () => {
  const { markup } = await renderBilling()

  assert.match(markup, />Partner</)
  assert.match(markup, /at no additional CRM subscription charge/)
  assert.doesNotMatch(
    markup,
    /Choose Starter|Choose Pro|\$0|\/month|Manage Stripe Billing/,
  )
})

test("Partner and a paid Stripe subscription retain separate billing", async () => {
  const { markup, calls } = await renderBilling({
    subscription: starterSubscription,
  })

  assert.match(markup, /Separate Stripe subscription/)
  assert.match(markup, /Plan: Starter/)
  assert.match(markup, /Status: active/)
  assert.match(markup, /Manage Stripe Billing/)
  assert.doesNotMatch(markup, /Upgrade your plan|\/month/)
  assert.deepEqual(calls, ["access", "billing", "stripe-read"])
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
  assert.match(markup, /at no additional CRM subscription charge/)
  assert.match(markup, /Status: past due/)
  assert.match(markup, /Manage Stripe Billing/)
  assert.doesNotMatch(markup, /Choose Starter|Choose Pro|Upgrade your plan/)
})

test("standard Free billing still offers Starter and Pro", async () => {
  const { markup } = await renderBilling({ hasPartnerAccess: false })

  assert.match(markup, /Choose Starter/)
  assert.match(markup, /Choose Pro/)
  assert.match(markup, /bg-surface/)
  assert.doesNotMatch(markup, /bg-white|text-gray-/)
})

test("Legacy Partner presents Partner as primary and retains native Stripe options", async () => {
  const { markup } = await renderBilling({
    hasPartnerAccess: false,
    legacyBenefit: "partner",
    subscription: starterSubscription,
  })
  assert.match(markup, />Partner<\/h2>/)
  assert.match(markup, /Legacy Partner capacity benefits apply/)
  assert.match(markup, /Separate Stripe subscription/)
  assert.match(markup, /Plan: Starter/)
  assert.match(markup, /Upgrade your plan/)
  assert.doesNotMatch(markup, /additional CRM subscription charge/)
})

test("standard Pro billing presents Pro and keeps existing Stripe management", async () => {
  const { markup } = await renderBilling({
    hasPartnerAccess: false,
    subscription: { ...starterSubscription, plan_id: "pro" },
  })
  assert.match(markup, />Pro<\/h2>/)
  assert.match(markup, /Manage Billing/)
  assert.doesNotMatch(markup, /Upgrade your plan|Partner/)
})

test("a scheduled Managed Partner grant leaves Free current and hides checkout", async () => {
  const { markup } = await renderBilling({
    hasPartnerAccess: false,
    upgradeBlocked: true,
  })
  assert.match(markup, />Free<\/h2>/)
  assert.match(markup, /Managed Partner access is scheduled/)
  assert.doesNotMatch(
    markup,
    /Choose Starter|Choose Pro|additional CRM subscription charge/,
  )
})

test("an unavailable access read shows no purchase controls or Stripe details", async () => {
  const { markup, calls } = await renderBilling({
    accessError: { code: "42501" },
  })
  assert.match(markup, /Unable to verify workspace access/)
  assert.deepEqual(calls, ["access"])
})

test("a workspace admin receives no owner billing details", async () => {
  const { markup, calls } = await renderBilling({ role: "admin" })

  assert.match(markup, /Only organization owners can manage billing/)
  assert.deepEqual(calls, [])
})

test("a stale Checkout action checks Partner access before privileged reads or Stripe", async () => {
  const { calls, mocks } = fixture()
  const { createCheckoutSession } = loadAppModule(
    "org/[slug]/billing/actions.ts",
    {
      ...mocks,
      "next/navigation": { redirect: () => assert.fail("Unexpected redirect") },
      "@/app/lib/stripe/plans": {
        STRIPE_PLANS: { starter: { priceId: "price_synthetic" } },
      },
      "@/app/lib/stripe/reconcile-checkout": {},
    },
  )

  await assert.rejects(
    createCheckoutSession("synthetic", "starter"),
    /Third Generation Studios manages/,
  )
  assert.deepEqual(calls, ["partner"])
})

function upgradeFixture(options) {
  const { calls, mocks } = fixture({
    subscription: starterSubscription,
    ...options,
  })
  const actions = loadAppModule("org/[slug]/billing/upgrade-actions.ts", {
    ...mocks,
    "@/app/lib/stripe/plans": {
      STRIPE_PLANS: { starter: { priceId: "price_starter_synthetic" } },
    },
    "@/app/lib/stripe/recover-upgrade": {
      recoverUpgrade: async () => {
        calls.push("recover-upgrade")
        return { status: "completed" }
      },
    },
    "@/app/lib/stripe/verify-upgrade": {},
    "@/app/lib/stripe/upgrade-payment": {},
  })
  return { calls, ...actions }
}

test("direct paid upgrade is blocked before any Stripe request or reservation", async () => {
  const { calls, upgradeToPro } = upgradeFixture()
  await assert.rejects(upgradeToPro("synthetic"), /blocks new paid upgrades/)
  assert.deepEqual(calls, ["billing", "upgrade-policy"])
})

test("a scheduled Partner grant hides paid upgrades but preserves the billing portal", async () => {
  const { markup } = await renderBilling({
    hasPartnerAccess: false,
    upgradeBlocked: true,
    subscription: starterSubscription,
  })
  assert.doesNotMatch(markup, /Upgrade your plan/)
  assert.match(markup, /Manage Billing/)
})

test("ordinary Starter billing still offers a new Pro upgrade", async () => {
  const { markup } = await renderBilling({
    hasPartnerAccess: false,
    subscription: starterSubscription,
  })
  assert.match(markup, /Upgrade your plan/)
})

test("managed billing shows recovery separately from a new upgrade", async () => {
  const { markup } = await renderBilling({
    subscription: starterSubscription,
    existingChange: { id: "change-synthetic" },
  })
  assert.match(markup, /Existing Stripe upgrade/)
  assert.match(markup, /Manage Stripe Billing/)
  assert.doesNotMatch(markup, /Upgrade your plan/)
})

test("a Partner grant that wins the reservation race blocks the Stripe mutation", async () => {
  const { calls, upgradeToPro } = upgradeFixture({
    hasPartnerAccess: false,
    reservationError: { code: "P0001" },
  })
  await assert.rejects(upgradeToPro("synthetic"), /blocks new paid upgrades/)
  assert.deepEqual(calls, [
    "billing",
    "upgrade-policy",
    "stripe-read",
    "reserve-upgrade",
  ])
})

test("an existing Stripe upgrade can be recovered without opening a new reservation", async () => {
  const { calls, resumeProUpgrade } = upgradeFixture({
    existingChange: {
      id: "change-synthetic",
      change_type: "upgrade",
      status: "awaiting_payment",
      stripe_subscription_id: starterSubscription.stripe_subscription_id,
      stripe_invoice_id: "invoice-synthetic",
    },
  })
  assert.equal((await resumeProUpgrade("synthetic")).paymentStatus, "paid")
  assert.deepEqual(calls, ["billing", "recover-upgrade"])
})

test("stale recovery cannot initiate a charge once the previous upgrade is gone", async () => {
  const { calls, resumeProUpgrade } = upgradeFixture({
    hasPartnerAccess: false,
  })
  await assert.rejects(resumeProUpgrade("synthetic"), /No pending upgrade/)
  assert.deepEqual(calls, ["billing"])
})

test("operator grant action forwards UTC dates through the signed-in user's RPC", async () => {
  const calls = []
  const { grantManagedPartner } = loadAppModule(
    "admin/organizations/[id]/managed-partner-actions.ts",
    {
      "next/cache": { revalidatePath: (path) => calls.push(path) },
      "@/app/lib/supabase/server": {
        createClient: async () => ({
          rpc: async (name, args) => {
            assert.equal(name, "grant_crm_partner_access")
            calls.push(args)
            return { error: null }
          },
        }),
      },
    },
  )
  const form = new FormData()
  form.set("agreementRef", "synthetic:ref")
  form.set("startsAt", "2030-01-01T00:00")
  form.set("endsAt", "2031-01-01T00:00")
  assert.equal(await grantManagedPartner(organizationId, userId, form), null)
  assert.deepEqual(calls, [
    {
      org_uuid: organizationId,
      grant_uuid: userId,
      starts_at: "2030-01-01T00:00:00.000Z",
      ends_at: "2031-01-01T00:00:00.000Z",
      agreement_ref: "synthetic:ref",
    },
    `/admin/organizations/${organizationId}`,
  ])
})

test("operator can grant ongoing access while fixed terms still require a later end", async () => {
  const calls = []
  const { grantManagedPartner } = loadAppModule(
    "admin/organizations/[id]/managed-partner-actions.ts",
    {
      "next/cache": { revalidatePath: () => {} },
      "@/app/lib/supabase/server": {
        createClient: async () => ({
          rpc: async (name, args) => {
            calls.push([name, args])
            return { error: null }
          },
        }),
      },
    },
  )
  const form = new FormData()
  form.set("agreementRef", "synthetic:ongoing")
  form.set("startsAt", "2030-01-01T00:00")
  form.set("duration", "fixed-term")
  assert.match(
    await grantManagedPartner(organizationId, userId, form),
    /later than the start/,
  )
  form.set("duration", "unknown")
  assert.match(
    await grantManagedPartner(organizationId, userId, form),
    /Select an agreement duration/,
  )
  form.set("duration", "ongoing")
  assert.equal(await grantManagedPartner(organizationId, userId, form), null)
  assert.deepEqual(calls, [
    [
      "grant_crm_partner_access",
      {
        org_uuid: organizationId,
        grant_uuid: userId,
        starts_at: "2030-01-01T00:00:00.000Z",
        ends_at: null,
        agreement_ref: "synthetic:ongoing",
      },
    ],
  ])
})

test("direct operator revoke respects the database authorization result", async () => {
  const { revokeManagedPartner } = loadAppModule(
    "admin/organizations/[id]/managed-partner-actions.ts",
    {
      "next/cache": {
        revalidatePath: () => assert.fail("Unauthorized mutation"),
      },
      "@/app/lib/supabase/server": {
        createClient: async () => ({
          rpc: async (name, args) => {
            assert.equal(name, "revoke_crm_partner_access")
            assert.deepEqual(args, {
              org_uuid: organizationId,
              grant_uuid: userId,
            })
            return { error: { code: "42501", message: "Denied" } }
          },
        }),
      },
    },
  )
  assert.match(
    await revokeManagedPartner(organizationId, userId),
    /administrator access is required/,
  )
})

test("platform organization directory links to the existing managed Partner section", async () => {
  const organization = {
    organization_id: organizationId,
    organization_name: "Fixture Workspace",
    organization_slug: "fixture",
    benefit_level: "standard",
    organization_created_at: "2026-01-01T00:00:00.000Z",
  }
  const { default: Directory } = loadAppModule("admin/organizations/page.tsx", {
    "@/app/lib/supabase/server": {
      createClient: async () => ({
        rpc: async (name) => {
          assert.equal(name, "get_platform_organizations")
          return { data: [organization] }
        },
      }),
    },
  })
  const directory = renderToStaticMarkup(
    await Directory({ searchParams: Promise.resolve({}) }),
  )
  assert.ok(
    directory.includes(
      `href="/admin/organizations/${organizationId}#managed-partner-access"`,
    ),
  )
  assert.match(directory, /Managed Partner access.*for Fixture Workspace/)

  const { default: Details } = loadAppModule(
    "admin/organizations/[id]/page.tsx",
    {
      "@/app/lib/supabase/server": {
        createClient: async () => ({
          rpc(name, params) {
            assert.deepEqual(params, { org_uuid: organizationId })
            if (name === "get_platform_organization_details") {
              return { single: async () => ({ data: organization }) }
            }
            assert.equal(name, "list_platform_crm_partner_grants")
            return Promise.resolve({ data: [] })
          },
        }),
      },
      "./grant-partner-button": { GrantPartnerButton: () => null },
      "./maintenance-form": { MaintenanceForm: () => null },
      "./revoke-partner-button": { RevokePartnerButton: () => null },
      "./managed-partner-controls": {
        ManagedPartnerGrantForm: () => "Existing grant form",
        ManagedPartnerRevokeButton: () => null,
      },
    },
  )
  const details = renderToStaticMarkup(
    await Details({ params: Promise.resolve({ id: organizationId }) }),
  )
  assert.match(details, /id="managed-partner-access" tabindex="-1"/)
  assert.equal(details.match(/Existing grant form/g)?.length, 1)
})

test("settings exposes billing details only to owners and suppresses plan comparison for managed and scheduled access", async () => {
  for (const [role, partner, upgradeBlocked, canViewBilling] of [
    ["owner", false, false, true],
    ["owner", true, true, true],
    ["owner", false, true, true],
    ["admin", true, true, false],
    ["member", false, false, false],
  ]) {
    function query(data) {
      return {
        select() {
          return this
        },
        eq() {
          return this
        },
        maybeSingle: async () => ({ data }),
        order: async () => ({ data }),
        then: (resolve) => resolve({ data }),
      }
    }

    const { default: Settings } = loadAppModule(
      "org/[slug]/settings/page.tsx",
      {
        "@/lib/organizations": {
          getOrganization: async () => ({ id: organizationId }),
        },
        "@/app/lib/supabase/server": {
          createClient: async () => ({
            auth: { getUser: async () => ({ data: { user: { id: userId } } }) },
            from(table) {
              if (table === "organization_members") {
                return {
                  ...query([]),
                  eq(column, value) {
                    if (column === "status") assert.equal(value, "active")
                    return this
                  },
                  maybeSingle: async () => ({ data: { role } }),
                }
              }
              return query(
                table === "organization_lead_forms"
                  ? null
                  : table === "billing_plans"
                    ? [{ id: "free" }]
                    : [],
              )
            },
            rpc(name) {
              if (name === "get_organization_subscription_access") {
                return query({
                  ...standardAccess,
                  managed_partner_access: partner,
                  paid_upgrades_blocked: upgradeBlocked,
                })
              }
              return Promise.resolve({
                data:
                  name === "get_organization_subscription_usage"
                    ? [{ plan_id: "free" }]
                    : [],
              })
            },
          }),
        },
        "@/app/lib/auth/config": {
          getAuthConfig: () => ({ siteUrl: "http://localhost:3000" }),
        },
        ...Object.fromEntries(
          [
            ["organization-settings", "OrganizationSettings"],
            ["organization-profile", "OrganizationProfile"],
            ["organization-members", "OrganizationMembers"],
            ["organization-subscription", "OrganizationSubscription"],
            ["organization-plans", "OrganizationPlans"],
            ["organization-invitations", "OrganizationInvitations"],
            ["organization-lead-form", "OrganizationLeadForm"],
            ["website-lead-connections", "WebsiteLeadConnections"],
          ].map(([file, exported]) => [
            `@/app/components/crm/${file}`,
            { [exported]: () => null },
          ]),
        ),
        "@/app/components/crm/organization-plans": {
          OrganizationPlans: () => "Plan comparison fixture",
        },
      },
    )
    const markup = renderToStaticMarkup(
      await Settings({ params: Promise.resolve({ slug: "synthetic" }) }),
    )
    assert.match(markup, /href="#subscription-billing"/)
    assert.match(markup, /id="subscription-billing" tabindex="-1"/)
    assert.equal(
      markup.includes('href="/org/synthetic/billing"'),
      canViewBilling,
      role,
    )
    assert.equal(
      markup.includes("Plan comparison fixture"),
      !upgradeBlocked,
      role,
    )
  }
  const { markup } = await renderBilling()
  assert.match(markup, /href="\/org\/synthetic\/settings#subscription-billing"/)
})
