import type { CheckoutRequest, CheckoutQuote, ShippingAddress } from "./checkout-service"

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

const ALLOWED_FIELDS = new Set([
  "variantId",
  "quantity",
  "customerEmail",
  "idempotencyKey",
  "address",
  "quote",
  "quoteOnly",
])

function object(value: unknown): Record<string, unknown> | null {
  return value !== null && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown> : null
}

function address(value: unknown): ShippingAddress | null {
  const fields = object(value)
  if (!fields || Object.keys(fields).some(key =>
    !["name","line1","line2","city","region","postalCode","country"].includes(key))) return null
  const text = (key: string) => {
    const value = fields[key]
    return typeof value === "string" && value.length <= 160 && !/[\u0000-\u001f\u007f]/.test(value)
      ? value.trim() : null
  }
  const name = text("name")
  const line1 = text("line1")
  const line2 = fields.line2 === undefined ? "" : text("line2")
  const city = text("city")
  const region = text("region")?.toUpperCase()
  const postalCode = text("postalCode")
  if (!name || !line1 || line2 === null || !city || !region || !/^[A-Z]{2}$/.test(region) ||
      !postalCode || !/^\d{5}(-\d{4})?$/.test(postalCode) || fields.country !== "US") return null
  return { name, line1, line2, city, region, postalCode, country: "US" }
}

export function parseCheckoutQuote(value: unknown): CheckoutQuote | null {
  const fields = object(value)
  if (!fields || Object.keys(fields).length !== 4) return null
  const { subtotalCents, shippingCents, taxCents, totalCents } = fields
  if (typeof subtotalCents !== "number" || typeof shippingCents !== "number" ||
      typeof taxCents !== "number" || typeof totalCents !== "number" ||
      ![subtotalCents, shippingCents, taxCents, totalCents].every(cents =>
        Number.isSafeInteger(cents) && cents >= 0 && cents <= 99999999) ||
      subtotalCents < 1 || totalCents < 50 || totalCents !== subtotalCents + shippingCents + taxCents) return null
  return { subtotalCents, shippingCents, taxCents, totalCents }
}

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

  const base = {
    variantId: r.variantId.toLowerCase(),
    quantity: r.quantity,
    customerEmail: email,
    idempotencyKey: r.idempotencyKey.toLowerCase(),
  }
  if (r.address === undefined) return r.quote === undefined && r.quoteOnly === undefined ? base : null
  const shipping = address(r.address)
  if (!shipping) return null
  if (r.quoteOnly === true && r.quote === undefined) return { ...base, address: shipping, quoteOnly: true }
  const quote = parseCheckoutQuote(r.quote)
  return quote && r.quoteOnly === undefined ? { ...base, address: shipping, quote } : null
}
