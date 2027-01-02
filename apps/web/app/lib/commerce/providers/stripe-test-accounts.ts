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
