import test from "node:test"
import assert from "node:assert/strict"
import { createHash } from "node:crypto"
import { authorizeCommerceCheckout as authorize } from "./checkout-auth.ts"
import { isCommerceUuid } from "../validation.ts"

const authorizeCommerceCheckout = (header, env) =>
  authorize(header, env, isCommerceUuid)

const token = `commerce_test_${"a".repeat(64)}`
const authorization = `Bearer ${token}`

const env = {
  COMMERCE_CHECKOUT_ENABLED: "true",
  COMMERCE_STRIPE_ENABLED: "true",
  COMMERCE_CHECKOUT_API_KEY_HASH: createHash("sha256")
    .update(token)
    .digest("hex"),
  COMMERCE_CHECKOUT_ORGANIZATION_ID:
    "11111111-1111-1111-1111-111111111111",
  COMMERCE_CHECKOUT_STOREFRONT_ID:
    "22222222-2222-2222-2222-222222222222",
  COMMERCE_STRIPE_TEST_ACCOUNT_ID: "acct_mock123",
}

test("valid checkout credential returns configured scope", () => {
  assert.deepEqual(
    authorizeCommerceCheckout(authorization, env),
    {
      ok: true,
      scope: {
        organizationId: env.COMMERCE_CHECKOUT_ORGANIZATION_ID,
        storefrontId: env.COMMERCE_CHECKOUT_STOREFRONT_ID,
        providerAccountRef: env.COMMERCE_STRIPE_TEST_ACCOUNT_ID,
      },
    },
  )
})

for (const flag of [
  "COMMERCE_CHECKOUT_ENABLED",
  "COMMERCE_STRIPE_ENABLED",
]) {
  test(`${flag} fails closed`, () => {
    assert.deepEqual(
      authorizeCommerceCheckout(authorization, {
        ...env,
        [flag]: "false",
      }),
      { ok: false, status: 503 },
    )
  })
}

for (const header of [
  null,
  "",
  token,
  `Bearer commerce_test_${"b".repeat(64)}`,
  `Bearer commerce_live_${"a".repeat(64)}`,
  `Bearer crm_catalog_${"a".repeat(64)}`,
]) {
  test(`unauthorized credential rejected: ${header?.slice(0, 22)}`, () => {
    assert.deepEqual(
      authorizeCommerceCheckout(header, env),
      { ok: false, status: 401 },
    )
  })
}

for (const field of [
  "COMMERCE_CHECKOUT_API_KEY_HASH",
  "COMMERCE_CHECKOUT_ORGANIZATION_ID",
  "COMMERCE_CHECKOUT_STOREFRONT_ID",
  "COMMERCE_STRIPE_TEST_ACCOUNT_ID",
]) {
  test(`missing configuration rejected: ${field}`, () => {
    assert.deepEqual(
      authorizeCommerceCheckout(authorization, {
        ...env,
        [field]: undefined,
      }),
      { ok: false, status: 503 },
    )
  })

  test(`invalid configuration rejected: ${field}`, () => {
    assert.deepEqual(
      authorizeCommerceCheckout(authorization, {
        ...env,
        [field]: "invalid",
      }),
      { ok: false, status: 503 },
    )
  })
}
