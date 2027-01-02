import test from "node:test"
import assert from "node:assert/strict"
import { verifiedStripeFee, verifiedStripeRefund } from "./stripe-settlement.ts"
import { verifiedPrintifyOrder } from "./printify-order.ts"

const payment = { id: "pi_checkout", latest_charge: "ch_checkout", amount_received: 2700 }
const timestamp = 1767225600

test("Stripe settlement accepts retrieved succeeded refunds linked to the paid charge", () => {
  const refund = { id: "re_example", status: "succeeded", currency: "usd", payment_intent: payment.id,
    charge: payment.latest_charge, amount: 1350, created: timestamp }
  assert.deepEqual(verifiedStripeRefund(refund, payment), {
    kind: "refund", reference: "re_example", amountCents: 1350, occurredAt: "2026-01-01T00:00:00.000Z",
  })
  assert.equal(verifiedStripeRefund({ ...refund, status: "pending" }, payment), null)
  assert.equal(verifiedStripeRefund({ ...refund, charge: "ch_other" }, payment), null)
})

test("Stripe fee must match the source charge, amount and currency", () => {
  const transaction = { id: "txn_example", source: payment.latest_charge, type: "charge", currency: "usd",
    amount: 2700, fee: 109, created: timestamp }
  const charge = { id: payment.latest_charge, payment_intent: payment.id, status: "succeeded",
    livemode: false, amount_captured: 2700, currency: "usd", balance_transaction: transaction }
  assert.equal(verifiedStripeFee(charge, payment)?.amountCents, 109)
  assert.equal(verifiedStripeFee({ ...charge, balance_transaction: { ...transaction, currency: "eur" } }, payment), null)
  assert.equal(verifiedStripeFee({ ...charge, balance_transaction: { ...transaction, source: "ch_other" } }, payment), null)
})

test("Printify cost and shipment require a fulfilled order matching the saved mapping and fulfillment", () => {
  const expected = { id: "catalog-fixture", variant: 88, quantity: 1, fulfillmentId: "fulfillment-fixture",
    shopRef: "1234", orderRef: "supplier-fixture" }
  const response = { id: expected.orderRef, shop_id: 1234, metadata: { shop_order_id: expected.fulfillmentId },
    status: "fulfilled", line_items: [{ product_id: expected.id, variant_id: expected.variant, quantity: 1 }],
    total_price: 900, total_shipping: 500, total_tax: 100, shipments: [{ carrier: "USPS", number: "TEST001" }] }
  assert.deepEqual(verifiedPrintifyOrder(response, expected), { cents: 1500, tracking: { carrier: "USPS", tracking: "TEST001" } })
  assert.equal(verifiedPrintifyOrder({ ...response, status: "in-production" }, expected), null)
  assert.equal(verifiedPrintifyOrder({ ...response, shop_id: 9999 }, expected), null)
  assert.equal(verifiedPrintifyOrder({ ...response, line_items: [{ ...response.line_items[0], quantity: 2 }] }, expected), null)
})
