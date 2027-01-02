import { NextResponse } from "next/server"

import { createAdminClient } from "@/app/lib/supabase/admin"
import { isCommerceUuid } from "@/app/lib/commerce/validation"
import { checkoutEnabled, checkoutKeyHash, type WebsiteCheckoutScope } from "@/app/lib/commerce/server/checkout-auth"
import { readCheckoutBody } from "@/app/lib/commerce/server/checkout-body"
import { parseCheckoutRequest, parseCheckoutQuote } from "@/app/lib/commerce/server/checkout-request"
import { consumeCheckoutAttempt } from "@/app/lib/commerce/server/checkout-rate-limit"
import { createCheckoutRepository, readPhysicalCheckout } from "@/app/lib/commerce/server/checkout-repository"
import { CheckoutDestinationUnavailable, executeCommerceCheckout } from "@/app/lib/commerce/server/checkout-service"
import { stripeTestSetupMessage } from "@/app/lib/commerce/providers/stripe-test-accounts"
import { createStripeCommerceProvider } from "@/app/lib/commerce/providers/stripe-commerce-server"

export const runtime = "nodejs"

function reply(
  status: number,
  body: Record<string, unknown>,
) {
  return NextResponse.json(body, {
    status,
    headers: {
      "Cache-Control": "private, no-store",
      "X-Content-Type-Options": "nosniff",
      ...(status === 429
        ? { "Retry-After": "3600" }
        : {}),
    },
  })
}

export async function POST(request: Request) {
  if (!checkoutEnabled(process.env)) return reply(503, { status: "unavailable" })
  const keyHash = checkoutKeyHash(request.headers.get("authorization"))
  if (!keyHash) return reply(401, { status: "unavailable" })

  try {
    const body = await readCheckoutBody(request)

    if (!body.ok) {
      return reply(body.status, {
        status: "invalid_request",
      })
    }

    const checkout = parseCheckoutRequest(body.value)

    if (!checkout) {
      return reply(400, {
        status: "invalid_request",
      })
    }

    const { data, error } = await createAdminClient().rpc("commerce_resolve_website_checkout", {
      p_key_hash: keyHash, p_variant_id: checkout.variantId,
    })
    if (error) return reply(503, { status: "unavailable" })
    const scope = data as WebsiteCheckoutScope | null
    if (!scope || !isCommerceUuid(scope.organizationId) || !isCommerceUuid(scope.storefrontId)) {
      return reply(401, { status: "unavailable" })
    }
    if (!(await consumeCheckoutAttempt(scope))) return reply(429, { status: "rate_limited" })

    if (checkout.address && process.env.COMMERCE_PHYSICAL_CHECKOUT_ENABLED !== "true") {
      return reply(503, { status: "physical_checkout_disabled" })
    }

    if (stripeTestSetupMessage(scope.providerAccountRef)) return reply(503, { status: "test_checkout_unconfigured" })

    if (checkout.quoteOnly) {
      const quote = parseCheckoutQuote(await readPhysicalCheckout(scope, checkout))
      return quote ? reply(200, { status: "quoted", quote }) : reply(503, { status: "unavailable" })
    }

    const repository = createCheckoutRepository()
    const provider = await createStripeCommerceProvider(scope)

    const result = await executeCommerceCheckout(
      scope,
      checkout,
      repository,
      provider,
    )

    switch (result.status) {
      case "created":
        return reply(201, result)

      case "existing":
        return reply(200, result)

      case "quote_changed":
      case "uncertain":
        return reply(409, result)

      case "rejected":
        return reply(409, result)

      case "destination_unavailable":
        return reply(422, result)

      case "unavailable":
        return reply(503, result)
    }
  } catch (error) {
    if (error instanceof CheckoutDestinationUnavailable) return reply(422, { status: "destination_unavailable" })
    return reply(503, {
      status: "unavailable",
    })
  }
}
