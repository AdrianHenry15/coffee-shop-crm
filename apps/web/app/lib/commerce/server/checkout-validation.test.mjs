import test from "node:test"
import assert from "node:assert/strict"
import { parseCheckoutRequest } from "./checkout-request.ts"
import { parseCheckoutReservation } from "./checkout-reservation.ts"

const id = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"

const request = {
  variantId: id,
  quantity: 1,
  customerEmail: "test@example.invalid",
  idempotencyKey: id,
}

test("valid checkout request", () => {
  assert.deepEqual(parseCheckoutRequest(request), request)
})

test("request normalization", () => {
  assert.deepEqual(
    parseCheckoutRequest({
      ...request,
      variantId: id.toUpperCase(),
      customerEmail: " test@example.invalid ",
    }),
    request,
  )
})

for (const value of [null, [], "invalid", 123, {}]) {
  test(`invalid request shape: ${JSON.stringify(value)}`, () => {
    assert.equal(parseCheckoutRequest(value), null)
  })
}

for (const [field, value] of [
  ["variantId", "invalid"],
  ["idempotencyKey", "invalid"],
  ["quantity", 0],
  ["quantity", -1],
  ["quantity", 101],
  ["quantity", 1.5],
  ["quantity", "1"],
  ["customerEmail", "invalid"],
  ["customerEmail", "a".repeat(321) + "@example.invalid"],
  ["customerEmail", "a\u0000@example.invalid"],
  ["organizationId", id],
  ["storefrontId", id],
  ["amountCents", 1],
  ["providerAccountRef", "acct_wrong"],
  ["environment", "live"],
  ["currency", "EUR"],
]) {
  test(`reject invalid request field: ${field}=${String(value).slice(0, 24)}`, () => {
    assert.equal(
      parseCheckoutRequest({ ...request, [field]: value }),
      null,
    )
  })
}

const reservation = {
  id,
  organization_id: id,
  storefront_id: id,
  order_id: id,
  operation_key: id,
  provider_account_ref: "acct_mock123",
  provider: "stripe",
  environment: "test",
  currency: "USD",
  amount_cents: 1900,
  status: "reserved",
  provider_session_ref: null,
  retry_until: new Date(Date.now() + 3600000).toISOString(),
}

test("valid reservation accepted", () => {
  assert.deepEqual(
    parseCheckoutReservation(reservation),
    reservation,
  )
})

for (const status of ["uncertain", "rejected"]) {
  test(`valid ${status} reservation`, () => {
    assert.equal(
      parseCheckoutReservation({ ...reservation, status }).status,
      status,
    )
  })
}

test("valid recorded test session", () => {
  const result = parseCheckoutReservation({
    ...reservation,
    status: "session_created",
    provider_session_ref: "cs_test_mock123",
  })

  assert.equal(result.status, "session_created")
  assert.equal(result.provider_session_ref, "cs_test_mock123")
})

for (const value of [null, [], "invalid", {}]) {
  test(`invalid reservation shape: ${JSON.stringify(value)}`, () => {
    assert.throws(() => parseCheckoutReservation(value))
  })
}

for (const [field, value] of [
  ["id", "invalid"],
  ["organization_id", "invalid"],
  ["storefront_id", "invalid"],
  ["order_id", "invalid"],
  ["operation_key", "invalid"],
  ["provider_account_ref", "invalid"],
  ["provider", "other"],
  ["environment", "live"],
  ["currency", "EUR"],
  ["amount_cents", 49],
  ["amount_cents", 100000000],
  ["amount_cents", 19.5],
  ["amount_cents", "1900"],
  ["retry_until", "invalid"],
  ["status", "paid"],
  ["status", "session_created"],
  ["provider_session_ref", "cs_test_mock123"],
]) {
  test(`reject malformed reservation: ${field}=${value}`, () => {
    assert.throws(() => parseCheckoutReservation({
      ...reservation,
      [field]: value,
    }))
  })
}

test("recorded live session denied", () => {
  assert.throws(() => parseCheckoutReservation({
    ...reservation,
    status: "session_created",
    provider_session_ref: "cs_live_mock123",
  }))
})

test("physical checkout requires valid US address and a complete accepted integer-cent quote", () => {
  const address = { name: "Test Buyer", line1: "1 Test Street", city: "Test City", region: "ca",
    postalCode: "90001", country: "US" }
  const quote = { subtotalCents: 2000, shippingCents: 500, taxCents: 200, totalCents: 2700 }
  assert.equal(parseCheckoutRequest({ ...request, address, quoteOnly: true })?.address.region, "CA")
  assert.deepEqual(parseCheckoutRequest({ ...request, address, quote })?.quote, quote)
  assert.equal(parseCheckoutRequest({ ...request, address }), null)
  assert.equal(parseCheckoutRequest({ ...request, address, quote: { ...quote, totalCents: 2500 } }), null)
  assert.equal(parseCheckoutRequest({ ...request, address: { ...address, country: "CA" }, quote }), null)
})
