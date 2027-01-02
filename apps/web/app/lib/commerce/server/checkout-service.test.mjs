import test from "node:test"
import assert from "node:assert/strict"
import { executeCommerceCheckout } from "./checkout-service.ts"

const scope = {
  organizationId: "11111111-1111-1111-1111-111111111111",
  storefrontId: "22222222-2222-2222-2222-222222222222",
  providerAccountRef: "acct_mock123",
}

const request = {
  variantId: "33333333-3333-3333-3333-333333333333",
  quantity: 1,
  customerEmail: "checkout@example.invalid",
  idempotencyKey: "44444444-4444-4444-4444-444444444444",
}

function fixture() {
  const calls = []

  const reservation = {
    id: "55555555-5555-5555-5555-555555555555",
    organization_id: scope.organizationId,
    storefront_id: scope.storefrontId,
    order_id: "66666666-6666-6666-6666-666666666666",
    operation_key: "77777777-7777-7777-7777-777777777777",
    provider_account_ref: scope.providerAccountRef,
    provider: "stripe",
    environment: "test",
    currency: "USD",
    amount_cents: 1900,
    status: "reserved",
    provider_session_ref: null,
    retry_until: new Date(Date.now() + 3600000).toISOString(),
  }

  const repository = {
    async prepare() {
      calls.push("prepare")
      return { ...reservation }
    },
    async claim() {
      calls.push("claim")
      return { ...reservation, status: "uncertain" }
    },
    async record(_scope, id, key, session) {
      calls.push("record")
      assert.equal(id, reservation.id)
      assert.equal(key, reservation.operation_key)
      return {
        ...reservation,
        status: "session_created",
        provider_session_ref: session,
      }
    },
  }

  const provider = {
    provider: "stripe",
    async createPaymentSession(input) {
      calls.push("stripe")
      assert.equal(input.amount.amountCents, 1900)
      assert.equal(input.context.environment, "test")
      assert.equal(input.operationKey, reservation.operation_key)
      return {
        status: "accepted",
        data: {
          providerSessionRef: "cs_test_mock123",
          checkoutUrl: "https://checkout.stripe.com/c/pay/mock123",
        },
      }
    },
  }

  return {
    calls,
    reservation,
    repository,
    provider,
    run: () => executeCommerceCheckout(
      scope, request, repository, provider,
    ),
  }
}

test("checkout follows prepare, claim, Stripe, record sequence", async () => {
  const f = fixture()
  const result = await f.run()
  assert.equal(result.status, "created")
  assert.equal(result.orderId, f.reservation.order_id)
  assert.deepEqual(f.calls, ["prepare", "claim", "stripe", "record"])
})

for (const [state, expected] of [
  ["session_created", "existing"],
  ["uncertain", "uncertain"],
  ["rejected", "rejected"],
]) {
  test(`${state} reservation does not contact Stripe`, async () => {
    const f = fixture()
    f.reservation.status = state
    assert.equal((await f.run()).status, expected)
    assert.deepEqual(f.calls, ["prepare"])
  })
}

for (const [field, value] of [
  ["organization_id", "wrong"],
  ["storefront_id", "wrong"],
  ["provider_account_ref", "acct_wrong"],
  ["environment", "live"],
  ["currency", "EUR"],
  ["amount_cents", 49],
  ["amount_cents", 100000000],
]) {
  test(`invalid reservation ${field}=${value} denied`, async () => {
    const f = fixture()
    f.reservation[field] = value
    assert.equal((await f.run()).status, "unavailable")
    assert.deepEqual(f.calls, ["prepare"])
  })
}

test("expired reservation cannot be claimed", async () => {
  const f = fixture()
  f.reservation.retry_until = new Date(Date.now() - 1000).toISOString()
  assert.equal((await f.run()).status, "rejected")
  assert.deepEqual(f.calls, ["prepare"])
})

test("preparation failure prevents Stripe request", async () => {
  const f = fixture()
  f.repository.prepare = async () => {
    throw new Error("database unavailable")
  }
  assert.equal((await f.run()).status, "unavailable")
  assert.deepEqual(f.calls, [])
})

test("failed claim prevents Stripe request", async () => {
  const f = fixture()
  f.repository.claim = async () => {
    throw new Error("claim unavailable")
  }
  assert.equal((await f.run()).status, "uncertain")
  assert.deepEqual(f.calls, ["prepare"])
})

test("changed claim amount prevents Stripe request", async () => {
  const f = fixture()
  f.repository.claim = async () => ({
    ...f.reservation,
    status: "uncertain",
    amount_cents: 2000,
  })
  assert.equal((await f.run()).status, "uncertain")
  assert.deepEqual(f.calls, ["prepare"])
})

for (const status of ["rejected", "uncertain"]) {
  test(`provider ${status} requires reconciliation`, async () => {
    const f = fixture()
    f.provider.createPaymentSession = async () => ({
      status,
      code: "mock_failure",
    })
    assert.equal((await f.run()).status, "uncertain")
    assert.deepEqual(f.calls, ["prepare", "claim"])
  })
}

for (const [session, url] of [
  ["cs_live_mock123", "https://checkout.stripe.com/c/pay/mock"],
  ["cs_test_mock123", "https://example.invalid/pay"],
  ["cs_test_mock123", "http://checkout.stripe.com/pay"],
]) {
  test(`invalid provider response ${session} ${url}`, async () => {
    const f = fixture()
    f.provider.createPaymentSession = async () => ({
      status: "accepted",
      data: {
        providerSessionRef: session,
        checkoutUrl: url,
      },
    })
    assert.equal((await f.run()).status, "uncertain")
    assert.deepEqual(f.calls, ["prepare", "claim"])
  })
}

test("recording failure never exposes checkout URL", async () => {
  const f = fixture()
  f.repository.record = async () => {
    throw new Error("recording unavailable")
  }
  const result = await f.run()
  assert.equal(result.status, "uncertain")
  assert.equal("checkoutUrl" in result, false)
  assert.deepEqual(f.calls, ["prepare", "claim", "stripe"])
})

test("incorrect recorded session never exposes checkout URL", async () => {
  const f = fixture()
  f.repository.record = async () => ({
    ...f.reservation,
    status: "session_created",
    provider_session_ref: "cs_test_wrong",
  })
  const result = await f.run()
  assert.equal(result.status, "uncertain")
  assert.equal("checkoutUrl" in result, false)
})

test("an identical checkout retry can recover an open hosted URL without creating a session", async () => {
  const f = fixture()
  f.reservation.status = "session_created"
  f.reservation.provider_session_ref = "cs_test_mock123"
  f.provider.getOpenPaymentSession = async (input, id) => {
    f.calls.push("retrieve")
    assert.equal(input.operationKey, f.reservation.operation_key)
    assert.equal(id, f.reservation.provider_session_ref)
    return { status: "accepted", data: {
      providerSessionRef: id,
      checkoutUrl: "https://checkout.stripe.com/c/pay/mock123",
    } }
  }
  assert.deepEqual(await f.run(), {
    status: "existing", orderId: f.reservation.order_id,
    checkoutUrl: "https://checkout.stripe.com/c/pay/mock123",
  })
  assert.deepEqual(f.calls, ["prepare", "retrieve"])
})

test("an existing checkout retry never returns a URL for a different session", async () => {
  const f = fixture()
  f.reservation.status = "session_created"
  f.reservation.provider_session_ref = "cs_test_mock123"
  f.provider.getOpenPaymentSession = async () => ({
    status: "accepted", data: {
      providerSessionRef: "cs_test_mismatch",
      checkoutUrl: "https://checkout.stripe.com/c/pay/mismatch",
    },
  })
  assert.deepEqual(await f.run(), { status: "existing", orderId: f.reservation.order_id })
})
