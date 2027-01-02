import "server-only"

import Stripe from "stripe"
import {
  StripeCommercePaymentProvider,
} from "./stripe-payment-provider"
import { commerceStripeTestAccount } from "./stripe-test-accounts"
import type { WebsiteCheckoutScope } from "../server/checkout-auth"

export async function createStripeCommerceProvider(scope: WebsiteCheckoutScope) {
  if (process.env.COMMERCE_STRIPE_ENABLED !== "true") {
    throw new Error("Commerce Stripe integration is disabled")
  }
  const { secretKey, accountRef } = commerceStripeTestAccount(scope.providerAccountRef)
  const { successUrl, cancelUrl } = scope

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
