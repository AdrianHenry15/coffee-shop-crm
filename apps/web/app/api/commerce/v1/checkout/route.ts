import { NextResponse } from "next/server"

import { isCommerceUuid } from "@/app/lib/commerce/validation"
import { authorizeCommerceCheckout } from "@/app/lib/commerce/server/checkout-auth"
import { readCheckoutBody } from "@/app/lib/commerce/server/checkout-body"
import { parseCheckoutRequest } from "@/app/lib/commerce/server/checkout-request"
import { consumeCheckoutAttempt } from "@/app/lib/commerce/server/checkout-rate-limit"
import { createCheckoutRepository } from "@/app/lib/commerce/server/checkout-repository"
import { executeCommerceCheckout } from "@/app/lib/commerce/server/checkout-service"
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
  const authorization = authorizeCommerceCheckout(
    request.headers.get("authorization"),
    process.env,
    isCommerceUuid,
  )

  if (!authorization.ok) {
    return reply(authorization.status, {
      status: "unavailable",
    })
  }

  const scope = authorization.scope

  try {
    if (!(await consumeCheckoutAttempt(scope))) {
      return reply(429, {
        status: "rate_limited",
      })
    }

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

    const repository = createCheckoutRepository()
    const provider = await createStripeCommerceProvider()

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

      case "uncertain":
        return reply(409, result)

      case "rejected":
        return reply(409, result)

      case "unavailable":
        return reply(503, result)
    }
  } catch {
    return reply(503, {
      status: "unavailable",
    })
  }
}
