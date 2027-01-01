import test from "node:test"
import assert from "node:assert/strict"
import {
  validateCommerceStripeTestConfig,
} from "./stripe-test-config.ts"

test("valid dedicated test configuration accepted", () => {
  assert.deepEqual(
    validateCommerceStripeTestConfig(
      "sk_test_mock123",
      "acct_mock123",
    ),
    {
      secretKey: "sk_test_mock123",
      accountRef: "acct_mock123",
    },
  )
})

for (const key of [
  undefined,
  "",
  "sk_live_mock123",
  "rk_live_mock123",
  "pk_test_mock123",
  "rk_test_mock123",
  "sk_test_",
  "invalid",
]) {
  test(`invalid key rejected: ${key}`, () => {
    assert.throws(() =>
      validateCommerceStripeTestConfig(
        key,
        "acct_mock123",
      ),
    )
  })
}

for (const account of [
  undefined,
  "",
  "invalid",
  "acct_",
]) {
  test(`invalid account rejected: ${account}`, () => {
    assert.throws(() =>
      validateCommerceStripeTestConfig(
        "sk_test_mock123",
        account,
      ),
    )
  })
}
