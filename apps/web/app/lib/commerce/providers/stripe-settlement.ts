import type Stripe from "stripe"

export type StripeSettlement = {
  kind: "refund" | "fee"
  reference: string
  amountCents: number
  occurredAt: string
}

export function stripeReference(value: string | { id: string } | null | undefined) {
  return typeof value === "string" ? value : value?.id
}

export function verifiedStripeRefund(refund: Stripe.Refund, payment: Stripe.PaymentIntent): StripeSettlement | null {
  if (refund.status !== "succeeded" || refund.currency !== "usd" ||
    stripeReference(refund.payment_intent) !== payment.id ||
    stripeReference(refund.charge) !== stripeReference(payment.latest_charge) ||
    !/^re_[a-zA-Z0-9]+$/.test(refund.id) ||
    !Number.isSafeInteger(refund.amount) || refund.amount < 1 || refund.amount > payment.amount_received ||
    !Number.isSafeInteger(refund.created) || refund.created < 1) return null
  return { kind: "refund", reference: refund.id, amountCents: refund.amount, occurredAt: new Date(refund.created * 1000).toISOString() }
}

export function verifiedStripeFee(charge: Stripe.Charge, payment: Stripe.PaymentIntent): StripeSettlement | null {
  const transaction = charge.balance_transaction
  if (!transaction || typeof transaction === "string" || charge.livemode ||
    charge.id !== stripeReference(payment.latest_charge) || stripeReference(charge.payment_intent) !== payment.id ||
    charge.status !== "succeeded" || charge.currency !== "usd" || charge.amount_captured !== payment.amount_received ||
    stripeReference(transaction.source) !== charge.id ||
    transaction.type !== "charge" || transaction.currency !== "usd" || transaction.amount !== charge.amount_captured ||
    !/^txn_[a-zA-Z0-9]+$/.test(transaction.id) || !Number.isSafeInteger(transaction.fee) ||
    transaction.fee < 0 || transaction.fee > charge.amount_captured ||
    !Number.isSafeInteger(transaction.created) || transaction.created < 1) return null
  return { kind: "fee", reference: transaction.id, amountCents: transaction.fee,
    occurredAt: new Date(transaction.created * 1000).toISOString() }
}
