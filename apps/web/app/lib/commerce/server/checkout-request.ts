import type { CheckoutRequest } from "./checkout-service"

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

const ALLOWED_FIELDS = new Set([
  "variantId",
  "quantity",
  "customerEmail",
  "idempotencyKey",
])

export function parseCheckoutRequest(
  value: unknown,
): CheckoutRequest | null {
  if (
    typeof value !== "object" ||
    value === null ||
    Array.isArray(value)
  ) {
    return null
  }

  const r = value as Record<string, unknown>

  if (
    Object.keys(r).length !== 4 ||
    Object.keys(r).some(key => !ALLOWED_FIELDS.has(key))
  ) {
    return null
  }

  if (
    typeof r.variantId !== "string" ||
    !UUID.test(r.variantId) ||
    typeof r.idempotencyKey !== "string" ||
    !UUID.test(r.idempotencyKey) ||
    typeof r.quantity !== "number" ||
    !Number.isInteger(r.quantity) ||
    r.quantity < 1 ||
    r.quantity > 100 ||
    typeof r.customerEmail !== "string"
  ) {
    return null
  }

  const email = r.customerEmail.trim()

  if (
    email.length > 320 ||
    !EMAIL.test(email) ||
    /[\u0000-\u001f\u007f]/.test(email)
  ) {
    return null
  }

  return {
    variantId: r.variantId.toLowerCase(),
    quantity: r.quantity,
    customerEmail: email,
    idempotencyKey: r.idempotencyKey.toLowerCase(),
  }
}
