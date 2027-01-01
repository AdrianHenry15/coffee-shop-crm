import "server-only"

import Stripe from "stripe"
import {
  StripeCommercePaymentProvider,
} from "./stripe-payment-provider"
import {
  validateCommerceStripeTestConfig,
} from "./stripe-test-config"

export async function createStripeCommerceProvider() {
  if (process.env.COMMERCE_STRIPE_ENABLED !== "true") {
    throw new Error("Commerce Stripe integration is disabled")
  }

  const { secretKey, accountRef } =
    validateCommerceStripeTestConfig(
      process.env.COMMERCE_STRIPE_TEST_SECRET_KEY,
      process.env.COMMERCE_STRIPE_TEST_ACCOUNT_ID,
    )

  const successUrl =
    process.env.COMMERCE_STRIPE_SUCCESS_URL

  const cancelUrl =
    process.env.COMMERCE_STRIPE_CANCEL_URL

  if (!successUrl || !cancelUrl) {
    throw new Error("Commerce redirect configuration missing")
  }

  const client = new Stripe(secretKey, {
    maxNetworkRetries: 2,
    timeout: 15000,
  })

  const account = await client.accounts.retrieve(null)

  if (account.id !== accountRef) {
    throw new Error("Commerce Stripe account mismatch")
  }

  return new StripeCommercePaymentProvider(client, {
    providerAccountRef: accountRef,
    successUrl,
    cancelUrl,
  })
}
