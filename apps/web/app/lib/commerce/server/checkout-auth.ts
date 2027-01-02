import { createHash } from "node:crypto"

export type CommerceCheckoutScope = Readonly<{
  organizationId: string
  storefrontId: string
  providerAccountRef: string
}>

export type WebsiteCheckoutScope = CommerceCheckoutScope & { successUrl: string; cancelUrl: string }

export function checkoutEnabled(env: Record<string, string | undefined>) {
  return (env.COMMERCE_PAYMENT_ENVIRONMENT ?? "test") === "test" &&
    env.COMMERCE_CHECKOUT_ENABLED === "true" && env.COMMERCE_STRIPE_ENABLED === "true"
}

export function checkoutKeyHash(authorization: string | null) {
  const match = /^Bearer (commerce_test_[a-f0-9]{64})$/.exec(authorization ?? "")
  return match ? createHash("sha256").update(match[1]).digest("hex") : null
}
