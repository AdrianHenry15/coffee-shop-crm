import type {
  CommerceDraftOrderRequest,
  CommerceValidationResult,
} from "./types"

const UUID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

const EMAIL_PATTERN =
  /^[^\s@]+@[^\s@]+\.[^\s@]+$/

export function isCommerceUuid(
  value: unknown,
): value is string {
  return (
    typeof value === "string" &&
    UUID_PATTERN.test(value)
  )
}

export function validateDraftOrderRequest(
  input: unknown,
): CommerceValidationResult<CommerceDraftOrderRequest> {
  if (
    typeof input !== "object" ||
    input === null ||
    Array.isArray(input)
  ) {
    return {
      success: false,
      error: "Invalid commerce request.",
    }
  }

  const request = input as Record<string, unknown>

  const {
    organizationId,
    storefrontId,
    variantId,
    quantity,
    customerEmail,
    idempotencyKey,
  } = request

  if (
    !isCommerceUuid(organizationId) ||
    !isCommerceUuid(storefrontId) ||
    !isCommerceUuid(variantId) ||
    !isCommerceUuid(idempotencyKey)
  ) {
    return {
      success: false,
      error: "Invalid commerce identifiers.",
    }
  }

  if (
    typeof quantity !== "number" ||
    !Number.isInteger(quantity) ||
    quantity < 1 ||
    quantity > 100
  ) {
    return {
      success: false,
      error: "Quantity must be between 1 and 100.",
    }
  }

  if (typeof customerEmail !== "string") {
    return {
      success: false,
      error: "Invalid customer email.",
    }
  }

  const email = customerEmail.trim()

  if (
    email.length > 320 ||
    !EMAIL_PATTERN.test(email)
  ) {
    return {
      success: false,
      error: "Invalid customer email.",
    }
  }

  return {
    success: true,
    data: {
      organizationId: organizationId.toLowerCase(),
      storefrontId: storefrontId.toLowerCase(),
      variantId: variantId.toLowerCase(),
      quantity,
      customerEmail: email,
      idempotencyKey: idempotencyKey.toLowerCase(),
    },
  }
}
