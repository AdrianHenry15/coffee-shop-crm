import test from "node:test"
import assert from "node:assert/strict"

import {
  calculateCommerceLineTotal,
  calculateCommerceTotals,
  isCommerceAmount,
  MAX_COMMERCE_UNIT_CENTS,
} from "./pricing.ts"

import {
  validateDraftOrderRequest,
} from "./validation.ts"

const validRequest = {
  organizationId: "11111111-1111-4111-8111-111111111111",
  storefrontId: "22222222-2222-4222-8222-222222222222",
  variantId: "33333333-3333-4333-8333-333333333333",
  idempotencyKey: "44444444-4444-4444-8444-444444444444",
  quantity: 2,
  customerEmail: "buyer@example.test",
}

test("valid draft order request", () => {
  assert.equal(
    validateDraftOrderRequest(validRequest).success,
    true,
  )
})

test("invalid request shapes are rejected", () => {
  for (const input of [null, [], "invalid", 123]) {
    assert.equal(
      validateDraftOrderRequest(input).success,
      false,
    )
  }
})

test("invalid tenant identifier is rejected", () => {
  assert.equal(
    validateDraftOrderRequest({
      ...validRequest,
      organizationId: "invalid",
    }).success,
    false,
  )
})

test("invalid idempotency key is rejected", () => {
  assert.equal(
    validateDraftOrderRequest({
      ...validRequest,
      idempotencyKey: "",
    }).success,
    false,
  )
})

test("invalid quantities are rejected", () => {
  for (const quantity of [0, -1, 101, 1.5, NaN, "2"]) {
    assert.equal(
      validateDraftOrderRequest({
        ...validRequest,
        quantity,
      }).success,
      false,
    )
  }
})

test("invalid emails are rejected", () => {
  for (const customerEmail of [
    "",
    "invalid",
    "a b@example.test",
    "a@@example.test",
  ]) {
    assert.equal(
      validateDraftOrderRequest({
        ...validRequest,
        customerEmail,
      }).success,
      false,
    )
  }
})

test("customer email whitespace is normalized", () => {
  const result = validateDraftOrderRequest({
    ...validRequest,
    customerEmail: " buyer@example.test ",
  })

  assert.equal(result.success, true)
  assert.equal(
    result.data.customerEmail,
    "buyer@example.test",
  )
})

test("browser supplied price is not trusted", () => {
  const result = validateDraftOrderRequest({
    ...validRequest,
    priceCents: 1,
  })

  assert.equal(result.success, true)
  assert.equal("priceCents" in result.data, false)
})

test("integer monetary amounts are validated", () => {
  assert.equal(isCommerceAmount(1900), true)
  assert.equal(isCommerceAmount(0), true)

  for (const amount of [-1, 1.5, NaN, Infinity, "1900"]) {
    assert.equal(isCommerceAmount(amount), false)
  }
})

test("digital order line total", () => {
  assert.equal(
    calculateCommerceLineTotal(1900, 2),
    3800,
  )
})

test("maximum supported line total remains safe", () => {
  assert.equal(
    Number.isSafeInteger(
      calculateCommerceLineTotal(
        MAX_COMMERCE_UNIT_CENTS,
        1000,
      ),
    ),
    true,
  )
})

test("invalid line pricing is rejected", () => {
  assert.throws(
    () => calculateCommerceLineTotal(-1, 1),
    RangeError,
  )

  assert.throws(
    () => calculateCommerceLineTotal(1900, 1001),
    RangeError,
  )

  assert.throws(
    () => calculateCommerceLineTotal(
      MAX_COMMERCE_UNIT_CENTS + 1,
      1,
    ),
    RangeError,
  )
})

test("digital order totals", () => {
  assert.deepEqual(
    calculateCommerceTotals({
      subtotalCents: 1900,
    }),
    {
      subtotalCents: 1900,
      shippingCents: 0,
      taxCents: 0,
      discountCents: 0,
      totalCents: 1900,
      currency: "USD",
    },
  )
})

test("physical order totals", () => {
  assert.equal(
    calculateCommerceTotals({
      subtotalCents: 2900,
      shippingCents: 499,
      taxCents: 200,
      discountCents: 300,
    }).totalCents,
    3299,
  )
})

test("excessive discount is rejected", () => {
  assert.throws(
    () => calculateCommerceTotals({
      subtotalCents: 100,
      discountCents: 101,
    }),
    RangeError,
  )
})

test("total overflow is rejected", () => {
  assert.throws(
    () => calculateCommerceTotals({
      subtotalCents: Number.MAX_SAFE_INTEGER,
      shippingCents: 1,
    }),
    RangeError,
  )
})

test("discount prevents unnecessary intermediate overflow", () => {
  assert.equal(
    calculateCommerceTotals({
      subtotalCents: Number.MAX_SAFE_INTEGER,
      discountCents: 100,
      shippingCents: 100,
    }).totalCents,
    Number.MAX_SAFE_INTEGER,
  )
})
