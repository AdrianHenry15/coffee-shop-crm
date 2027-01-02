import "server-only"

import { validateCommerceStripeTestConfig } from "./stripe-test-config"

export function commerceStripeTestAccount(accountId: string) {
  let secret = process.env.COMMERCE_STRIPE_TEST_SECRET_KEY
  let webhook = process.env.COMMERCE_STRIPE_TEST_WEBHOOK_SECRET
  const configured = process.env.COMMERCE_STRIPE_TEST_ACCOUNTS_JSON
  if (configured) {
    const values = JSON.parse(configured)
    const account = /^acct_[a-zA-Z0-9]+$/.test(accountId) && Object.hasOwn(values, accountId) ? values[accountId] : null
    secret = typeof account?.secretKey === "string" ? account.secretKey : undefined
    webhook = typeof account?.webhookSecret === "string" ? account.webhookSecret : undefined
  } else if (accountId !== process.env.COMMERCE_STRIPE_TEST_ACCOUNT_ID) {
    throw new Error("Stripe test account is not configured")
  }
  const config = validateCommerceStripeTestConfig(secret, accountId)
  return { ...config, webhookSecret: webhook }
}

export function stripeTestSetupMessage(accountId: string | null) {
  if (!accountId) return "Ask your operator to approve the Stripe test account and website return URLs."
  if ((process.env.COMMERCE_PAYMENT_ENVIRONMENT ?? "test") !== "test" ||
    process.env.COMMERCE_STRIPE_ENABLED !== "true" || process.env.COMMERCE_CHECKOUT_ENABLED !== "true") {
    return "Ask your operator to enable Stripe test checkout in the Coffeeshop test environment."
  }
  if (process.env.COMMERCE_STRIPE_WEBHOOK_ENABLED !== "true") {
    return "Ask your operator to enable and register the Stripe test webhook."
  }
  try {
    const config = commerceStripeTestAccount(accountId)
    if (!config.webhookSecret?.startsWith("whsec_")) {
      return "Ask your operator to configure the signing secret for this account’s test webhook."
    }
  } catch {
    return "Ask your operator to configure this Stripe test account’s server credentials."
  }
  return null
}
