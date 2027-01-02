import test from "node:test"
import assert from "node:assert/strict"
import { createHash } from "node:crypto"
import { checkoutEnabled, checkoutKeyHash } from "./checkout-auth.ts"

test("checkout accepts only test mode with both switches enabled", () => {
  const config = { COMMERCE_CHECKOUT_ENABLED: "true", COMMERCE_STRIPE_ENABLED: "true" }
  assert.equal(checkoutEnabled(config), true)
  assert.equal(checkoutEnabled({ ...config, COMMERCE_PAYMENT_ENVIRONMENT: "live" }), false)
  assert.equal(checkoutEnabled({ ...config, COMMERCE_STRIPE_ENABLED: "false" }), false)
})

test("checkout hashes a dedicated credential and excludes feed keys", () => {
  const token = "commerce_test_" + "a".repeat(64)
  assert.equal(checkoutKeyHash("Bearer " + token), createHash("sha256").update(token).digest("hex"))
  assert.equal(checkoutKeyHash("Bearer commerce_read_" + "a".repeat(64)), null)
  assert.equal(checkoutKeyHash(null), null)
})
