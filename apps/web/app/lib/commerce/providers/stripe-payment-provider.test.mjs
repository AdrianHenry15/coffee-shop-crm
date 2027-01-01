import test from "node:test"
import assert from "node:assert/strict"
import {
  StripeCommercePaymentProvider,
} from "./stripe-payment-provider.ts"

const config = {
  providerAccountRef: "acct_mock123",
  successUrl: "https://example.test/success",
  cancelUrl: "https://example.test/cancel",
}

const input = {
  context: {
    organizationId: "11111111-1111-4111-8111-111111111111",
    providerAccountRef: config.providerAccountRef,
    environment: "test",
  },
  orderId: "22222222-2222-4222-8222-222222222222",
  operationKey: "33333333-3333-4333-8333-333333333333",
  amount: {
    amountCents: 1900,
    currency: "USD",
  },
}

const session = {
  id: "cs_test_mock123",
  livemode: false,
  mode: "payment",
  status: "open",
  amount_total: 1900,
  currency: "usd",
  client_reference_id: input.orderId,
  url: "https://checkout.stripe.com/c/pay/mock123",
}

function fixture(overrides = {}, options = {}) {
  const calls = []

  const client = {
    checkout: {
      sessions: {
        async create(params, requestOptions) {
          calls.push({ params, requestOptions })

          if (options.throwError) {
            throw new Error("Simulated network failure")
          }

          return { ...session, ...overrides }
        },
      },
    },
  }

  return {
    calls,
    provider: new StripeCommercePaymentProvider(
      client,
      { ...config, ...options.config },
    ),
  }
}

test("valid checkout returns accepted session", async () => {
  const { provider, calls } = fixture()
  const result = await provider.createPaymentSession(input)

  assert.equal(result.status, "accepted")
  assert.equal(result.data.providerSessionRef, session.id)
  assert.equal(result.data.checkoutUrl, session.url)
  assert.equal(calls.length, 1)
  assert.equal(calls[0].params.mode, "payment")
  assert.deepEqual(
    calls[0].params.allowed_payment_method_types,
    ["card"],
  )
  assert.equal(
    calls[0].params.line_items[0].price_data.unit_amount,
    1900,
  )
})

test("checkout idempotency key remains stable", async () => {
  const { provider, calls } = fixture()

  await provider.createPaymentSession(input)
  await provider.createPaymentSession(input)

  assert.equal(calls.length, 2)
  assert.equal(
    calls[0].requestOptions.idempotencyKey,
    calls[1].requestOptions.idempotencyKey,
  )
  assert.equal(
    calls[0].requestOptions.idempotencyKey,
    `commerce:v1:${input.context.organizationId}:${input.operationKey}`,
  )
})

for (const amountCents of [0, 49, -1, 1.5, 100000000]) {
  test(`invalid amount rejected: ${amountCents}`, async () => {
    const { provider, calls } = fixture()

    const result = await provider.createPaymentSession({
      ...input,
      amount: { ...input.amount, amountCents },
    })

    assert.equal(result.status, "rejected")
    assert.equal(calls.length, 0)
  })
}

test("live environment rejected before request", async () => {
  const { provider, calls } = fixture()

  const result = await provider.createPaymentSession({
    ...input,
    context: { ...input.context, environment: "live" },
  })

  assert.equal(result.status, "rejected")
  assert.equal(calls.length, 0)
})

test("merchant account mismatch rejected", async () => {
  const { provider, calls } = fixture()

  const result = await provider.createPaymentSession({
    ...input,
    context: {
      ...input.context,
      providerAccountRef: "acct_other123",
    },
  })

  assert.equal(result.status, "rejected")
  assert.equal(calls.length, 0)
})

for (const [name, overrides] of [
  ["live response", { livemode: true }],
  ["incorrect amount", { amount_total: 2000 }],
  ["incorrect currency", { currency: "eur" }],
  ["incorrect order", { client_reference_id: "other" }],
  ["subscription session", { mode: "subscription" }],
  ["expired session", { status: "expired" }],
  ["missing checkout URL", { url: null }],
  ["untrusted checkout URL", { url: "https://example.test/pay" }],
  ["invalid session ID", { id: "cs_live_mock123" }],
]) {
  test(`${name} is not accepted`, async () => {
    const { provider } = fixture(overrides)
    const result = await provider.createPaymentSession(input)
    assert.equal(result.status, "uncertain")
  })
}

test("network failure preserves uncertain outcome", async () => {
  const { provider } = fixture({}, { throwError: true })
  const result = await provider.createPaymentSession(input)

  assert.equal(result.status, "uncertain")
})

test("insecure redirect rejected before request", async () => {
  const { provider, calls } = fixture({}, {
    config: { successUrl: "http://example.test/success" },
  })

  const result = await provider.createPaymentSession(input)

  assert.equal(result.status, "rejected")
  assert.equal(calls.length, 0)
})
