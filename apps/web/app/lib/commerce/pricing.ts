import type { CommerceOrderTotals } from "./types"

export const MAX_COMMERCE_CENTS =
  Number.MAX_SAFE_INTEGER

export const MAX_COMMERCE_UNIT_CENTS =
  9_007_199_254_740

export function isCommerceAmount(
  value: unknown,
): value is number {
  return (
    typeof value === "number" &&
    Number.isSafeInteger(value) &&
    value >= 0
  )
}

export function calculateCommerceLineTotal(
  unitPriceCents: number,
  quantity: number,
): number {
  if (
    !isCommerceAmount(unitPriceCents) ||
    unitPriceCents > MAX_COMMERCE_UNIT_CENTS
  ) {
    throw new RangeError("Invalid commerce unit price.")
  }

  if (
    !Number.isInteger(quantity) ||
    quantity < 1 ||
    quantity > 1000
  ) {
    throw new RangeError("Invalid commerce quantity.")
  }

  const total = unitPriceCents * quantity

  if (!isCommerceAmount(total)) {
    throw new RangeError("Commerce line total overflow.")
  }

  return total
}

export function calculateCommerceTotals(
  input: Readonly<{
    subtotalCents: number
    shippingCents?: number
    taxCents?: number
    discountCents?: number
  }>,
): CommerceOrderTotals {
  const {
    subtotalCents,
    shippingCents = 0,
    taxCents = 0,
    discountCents = 0,
  } = input

  if (
    ![
      subtotalCents,
      shippingCents,
      taxCents,
      discountCents,
    ].every(isCommerceAmount)
  ) {
    throw new RangeError("Invalid commerce amount.")
  }

  if (discountCents > subtotalCents) {
    throw new RangeError(
      "Discount cannot exceed subtotal.",
    )
  }

  // Subtract first to avoid intermediate overflow.
  const discountedSubtotal =
    subtotalCents - discountCents

  const beforeTax =
    discountedSubtotal + shippingCents

  if (!isCommerceAmount(beforeTax)) {
    throw new RangeError("Commerce total overflow.")
  }

  const totalCents = beforeTax + taxCents

  if (!isCommerceAmount(totalCents)) {
    throw new RangeError("Commerce total overflow.")
  }

  return {
    subtotalCents,
    shippingCents,
    taxCents,
    discountCents,
    totalCents,
    currency: "USD",
  }
}
