import type { CheckoutReservation } from "./checkout-service"

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/

function isUuid(value: unknown): value is string {
  return typeof value === "string" && UUID.test(value)
}

export function parseCheckoutReservation(
  value: unknown,
): CheckoutReservation {
  if (
    typeof value !== "object" ||
    value === null ||
    Array.isArray(value)
  ) {
    throw new Error("Invalid checkout reservation")
  }

  const r = value as Record<string, unknown>

  if (
    !isUuid(r.id) ||
    !isUuid(r.organization_id) ||
    !isUuid(r.storefront_id) ||
    !isUuid(r.order_id) ||
    !isUuid(r.operation_key) ||
    typeof r.provider_account_ref !== "string" ||
    !/^acct_[a-zA-Z0-9]+$/.test(r.provider_account_ref) ||
    r.provider_account_ref.length > 255 ||
    r.provider !== "stripe" ||
    r.environment !== "test" ||
    r.currency !== "USD" ||
    typeof r.amount_cents !== "number" ||
    !Number.isSafeInteger(r.amount_cents) ||
    r.amount_cents < 50 ||
    r.amount_cents > 99999999 ||
    typeof r.retry_until !== "string" ||
    !Number.isFinite(Date.parse(r.retry_until))
  ) {
    throw new Error("Invalid checkout reservation identity")
  }

  const status = r.status

  if (
    status !== "reserved" &&
    status !== "uncertain" &&
    status !== "session_created" &&
    status !== "rejected"
  ) {
    throw new Error("Invalid checkout reservation status")
  }

  const session = r.provider_session_ref

  if (status === "session_created") {
    if (
      typeof session !== "string" ||
      !/^cs_test_[a-zA-Z0-9_]+$/.test(session) ||
      session.length > 255
    ) {
      throw new Error("Invalid checkout session reference")
    }
  } else if (session !== null) {
    throw new Error("Unexpected checkout session reference")
  }

  return {
    id: r.id,
    organization_id: r.organization_id,
    storefront_id: r.storefront_id,
    order_id: r.order_id,
    operation_key: r.operation_key,
    provider_account_ref: r.provider_account_ref,
    provider: "stripe",
    environment: "test",
    currency: "USD",
    amount_cents: r.amount_cents,
    status,
    provider_session_ref: session,
    retry_until: r.retry_until,
  }
}
