import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { mkdirSync, writeFileSync } from "node:fs"
import { createRequire, registerHooks } from "node:module"
import { dirname, join } from "node:path"
import { pathToFileURL } from "node:url"

const revisions = {
  legacy: "cd92274aeadb95b101f3813d5188e1a915f8065b",
  current: "f47d6d109adc679686d9c05ba64b4434525aed2b",
}
const route = "src/app/api/stripe/webhook/route.ts"
const files = [
  route,
  "src/lib/website-manager/stripe-mode.ts",
  "src/lib/website-manager/sync-stripe-invoice.ts",
  "src/lib/website-manager/verify-stripe-checkout.ts",
]

// Load the production-source handlers verbatim. Stripe is in-process and only
// the database calls needed by a Stripe completion go to the disposable cluster.
export async function withCheckoutWebhooks(checkout, directory, asService, run) {
  const require = createRequire(join(checkout, "package.json"))
  const Stripe = require("stripe")
  const stripeKey = "sk_test_webhook_fixture_only"
  const signingSecret = "whsec_webhook_fixture_only"
  const client = new Stripe(stripeKey)
  const sessions = new Map()
  const subscriptions = new Map()
  const env = {
    VERCEL_ENV: "development",
    WM_STRIPE_TEST_CHECKOUT_ENABLED: "true",
    STRIPE_SECRET_KEY: stripeKey,
    STRIPE_WEBHOOK_SECRET: signingSecret,
    NEXT_PUBLIC_SUPABASE_URL: "http://127.0.0.1:54321",
    WM_SUPABASE_SECRET_KEY: "fixture-service",
  }
  const savedEnv = Object.fromEntries(Object.keys(env).map(key => [key, process.env[key]]))
  const key = Symbol.for("wm.billing.compatibility.fixture")
  assert.equal(globalThis[key], undefined)
  const roots = new Map()
  for (const [version, ref] of Object.entries(revisions)) {
    const root = join(directory, version)
    roots.set(version, pathToFileURL(root + "/"))
    for (const file of files) {
      const target = join(root, file)
      mkdirSync(dirname(target), { recursive: true })
      writeFileSync(target, execFileSync("git", ["-C", checkout, "show", `${ref}:${file}`]))
    }
  }

  globalThis[key] = {
    Stripe: class FixtureStripe {
      constructor(secret) {
        assert.equal(secret, stripeKey)
        this.webhooks = client.webhooks
        this.checkout = { sessions: { retrieve: async id => {
          assert.ok(sessions.has(id))
          return sessions.get(id)
        } } }
        this.subscriptions = { retrieve: async id => {
          assert.ok(subscriptions.has(id))
          return subscriptions.get(id)
        } }
      }
    },
    createClient: (url, secret) => {
      assert.equal(url, env.NEXT_PUBLIC_SUPABASE_URL)
      assert.equal(secret, env.WM_SUPABASE_SECRET_KEY)
      return {
        from(table) {
          assert.equal(table, "wm_stripe_checkout_attempts")
          return { select: () => ({ eq: (column, id) => {
            assert.equal(column, "id")
            return { maybeSingle: async () => asService(async db => {
              const result = await db.query(
                "select id, website_id, billing_user_id, stripe_livemode, stripe_price_id, stripe_session_id from public.wm_stripe_checkout_attempts where id=$1",
                [id])
              return { data: result.rows[0] ?? null, error: null }
            }) }
          } }) }
        },
        async rpc(name, args) {
          try {
            assert.ok(["wm_bind_stripe_checkout", "wm_finalize_stripe_checkout"].includes(name))
            const data = await asService(async db => (await db.query(
              `select public.${name}($1,$2,$3,$4,$5) as value`,
              [args.p_attempt_id, args.p_session_id, args.p_customer_id, args.p_subscription_id, args.p_livemode],
            )).rows[0].value)
            return { data, error: null }
          } catch (error) {
            return { data: null, error }
          }
        },
      }
    },
  }
  const backplane = "globalThis[Symbol.for('wm.billing.compatibility.fixture')]"
  const hooks = registerHooks({
    resolve(specifier, context, nextResolve) {
      const root = [...roots.values()].find(candidate => context.parentURL?.startsWith(candidate.href))
      if (root && specifier.startsWith("@/")) {
        return nextResolve(new URL("src/" + specifier.slice(2) + ".ts", root).href, context)
      }
      if (root && specifier === "stripe") {
        return nextResolve("data:text/javascript," + encodeURIComponent(`export default ${backplane}.Stripe`), context)
      }
      if (root && specifier === "@supabase/supabase-js") {
        return nextResolve("data:text/javascript," + encodeURIComponent(`export const createClient = ${backplane}.createClient`), context)
      }
      return nextResolve(specifier, context)
    },
  })
  Object.assign(process.env, env)
  try {
    const handlers = new Map()
    for (const [version, root] of roots) {
      handlers.set(version, (await import(new URL(route, root))).POST)
    }
    await run(async (version, { id, website, user, session, customer, subscription }) => {
      const metadata = {
        source: "tgs_website_manager", website_id: website, billing_user_id: user,
        checkout_attempt_id: id,
      }
      const lines = { has_more: false, data: [{ price: { id: "price_wm_fixture" }, quantity: 1 }] }
      const sessionData = {
        id: session, metadata, client_reference_id: id, mode: "subscription", status: "complete",
        livemode: false, customer, subscription, line_items: lines,
      }
      sessions.set(session, sessionData)
      subscriptions.set(subscription, { id: subscription, livemode: false, customer, metadata, items: lines })
      const payload = JSON.stringify({
        id: "evt_" + session, type: "checkout.session.completed", livemode: false,
        data: { object: sessionData },
      })
      return handlers.get(version)(new Request("http://127.0.0.1/api/stripe/webhook", {
        method: "POST",
        body: payload,
        headers: { "Stripe-Signature": client.webhooks.generateTestHeaderString({ payload, secret: signingSecret }) },
      }))
    })
  } finally {
    hooks.deregister()
    delete globalThis[key]
    for (const [name, value] of Object.entries(savedEnv)) {
      if (value === undefined) delete process.env[name]
      else process.env[name] = value
    }
  }
}
