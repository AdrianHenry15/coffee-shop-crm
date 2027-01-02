import { createHash } from "node:crypto"
import { NextResponse } from "next/server"
import Stripe from "stripe"

import { createAdminClient } from "@/app/lib/supabase/admin"
import { isCommerceUuid } from "@/app/lib/commerce/validation"
import { validateCommerceStripeTestConfig } from "@/app/lib/commerce/providers/stripe-test-config"

import { stripeReference, verifiedStripeFee, verifiedStripeRefund, type StripeSettlement } from "@/app/lib/commerce/providers/stripe-settlement"

export const runtime = "nodejs"

function reply(status: number, result: string) {
  return NextResponse.json(
    { status: result },
    {
      status,
      headers: {
        "Cache-Control": "private, no-store",
      },
    },
  )
}

export async function POST(request: Request) {
  if (
    (process.env.COMMERCE_PAYMENT_ENVIRONMENT ?? "test") !== "test" ||
    process.env.COMMERCE_STRIPE_ENABLED !== "true" ||
    process.env.COMMERCE_STRIPE_WEBHOOK_ENABLED !== "true"
  ) {
    return reply(503, "unavailable")
  }

  const webhookSecret =
    process.env.COMMERCE_STRIPE_TEST_WEBHOOK_SECRET

  const signature = request.headers.get("stripe-signature")

  if (!webhookSecret?.startsWith("whsec_")) {
    return reply(503, "unavailable")
  }

  if (!signature) {
    return reply(400, "invalid_signature")
  }

  try {
    const { secretKey, accountRef } =
      validateCommerceStripeTestConfig(
        process.env.COMMERCE_STRIPE_TEST_SECRET_KEY,
        process.env.COMMERCE_STRIPE_TEST_ACCOUNT_ID,
      )

    const stripe = new Stripe(secretKey, {
      timeout: 15000,
      maxNetworkRetries: 2,
    })

    const reader = request.body?.getReader()

    if (!reader) {
      return reply(400, "invalid_request")
    }

    const chunks: Uint8Array[] = []
    let size = 0

    const timer = setTimeout(() => {
      void reader.cancel().catch(() => {})
    }, 5000)

    try {
      while (true) {
        const { done, value } = await reader.read()

        if (done) break

        size += value.byteLength

        if (size > 262144) {
          void reader.cancel().catch(() => {})
          return reply(413, "invalid_request")
        }

        chunks.push(value)
      }
    } finally {
      clearTimeout(timer)
      reader.releaseLock()
    }

    const payload = Buffer.concat(chunks)

    let event: Stripe.Event

    try {
      event = stripe.webhooks.constructEvent(
        payload,
        signature,
        webhookSecret,
      )
    } catch {
      return reply(400, "invalid_signature")
    }

    if (event.livemode !== false) {
      return reply(400, "invalid_environment")
    }

    const checkoutEvent = event.type === "checkout.session.completed" || event.type === "checkout.session.expired"
    const refundEvent = event.type === "refund.created" || event.type === "refund.updated"
    const feeEvent = event.type === "charge.updated"
    if (!checkoutEvent && !refundEvent && !feeEvent) return reply(200, "ignored")

    if (event.account && event.account !== accountRef) return reply(400, "invalid_account")

    const account = await stripe.accounts.retrieve(null)
    if (account.id !== accountRef) return reply(503, "unavailable")

    let sessionRef: string
    let refund: Stripe.Refund | undefined
    if (checkoutEvent) {
      const incoming = event.data.object as Stripe.Checkout.Session
      if (incoming.metadata?.application !== "coffeeshop_commerce") return reply(200, "ignored")
      sessionRef = incoming.id
    } else {
      if (event.type === "refund.created" || event.type === "refund.updated") {
        refund = await stripe.refunds.retrieve(event.data.object.id)
        if (refund.id !== event.data.object.id) return reply(409, "reconciliation_required")
        if (refund.status !== "succeeded") return reply(200, "ignored")
      }
      const paymentRef = stripeReference((refund ?? event.data.object as Stripe.Charge).payment_intent)
      if (!paymentRef) return reply(200, "ignored")
      const sessions = await stripe.checkout.sessions.list({ payment_intent: paymentRef, limit: 10 })
      const related = sessions.data.find(session => session.metadata?.application === "coffeeshop_commerce")
      if (!related) return reply(200, "ignored")
      sessionRef = related.id
    }

    const expired = event.type === "checkout.session.expired"
    const session = await stripe.checkout.sessions.retrieve(sessionRef, {
      expand: ["payment_intent.latest_charge.balance_transaction"],
    })

    const metadata = session.metadata
    const payment = session.payment_intent

    if (
      session.id !== sessionRef ||
      session.livemode !== false ||
      !session.id.startsWith("cs_test_") ||
      session.mode !== "payment" ||
      session.status !== (expired ? "expired" : "complete") ||
      session.payment_status !== (expired ? "unpaid" : "paid") ||
      session.currency !== "usd" ||
      metadata?.application !== "coffeeshop_commerce" ||
      metadata.environment !== "test" ||
      !isCommerceUuid(metadata.organization_id) ||
      !isCommerceUuid(metadata.order_id) ||
      !isCommerceUuid(metadata.operation_key) ||
      session.client_reference_id !== metadata.order_id ||
      typeof session.amount_total !== "number" ||
      !Number.isSafeInteger(session.amount_total)
    ) {
      return reply(409, "reconciliation_required")
    }

    const admin = createAdminClient()
    const args = {
      p_organization_id: metadata.organization_id,
      p_order_id: metadata.order_id,
      p_operation_key: metadata.operation_key,
      p_account_ref: accountRef,
      p_session_ref: session.id,
      p_event_ref: event.id,
      p_payload_sha256: createHash("sha256").update(payload).digest("hex"),
      p_amount_cents: session.amount_total,
    }

    if (expired) {
      const { data, error } = await admin.rpc("commerce_expire_stripe_checkout", args)
      if (error || !data || typeof data !== "object" || Array.isArray(data) ||
        !["cancelled", "existing"].includes(String(data.status))) {
        return reply(503, "reconciliation_required")
      }
      return reply(200, String(data.status))
    }

    if (
      !payment ||
      typeof payment === "string" ||
      payment.livemode !== false ||
      payment.status !== "succeeded" ||
      payment.currency !== "usd" ||
      payment.amount !== session.amount_total ||
      payment.amount_received !== session.amount_total
    ) {
      return reply(409, "reconciliation_required")
    }

    const recordSettlement = async (entry: StripeSettlement) => {
      const { error } = await admin.rpc("commerce_record_stripe_settlement", {
        p_organization_id: args.p_organization_id,
        p_order_id: args.p_order_id,
        p_account_ref: accountRef,
        p_payment_ref: payment.id,
        p_kind: entry.kind,
        p_reference: entry.reference,
        p_cents: entry.amountCents,
        p_occurred_at: entry.occurredAt,
      })
      if (error) throw new Error("Stripe settlement requires reconciliation")
    }
    const charge = payment.latest_charge
    const fee = charge && typeof charge !== "string" ? verifiedStripeFee(charge, payment) : null
    if (refund) {
      const entry = verifiedStripeRefund(refund, payment)
      if (!entry) return reply(409, "reconciliation_required")
      await recordSettlement(entry)
      return reply(200, "refunded")
    }
    if (event.type === "charge.updated") {
      if (!charge || typeof charge === "string" || charge.id !== event.data.object.id || !fee) {
        return reply(200, "ignored")
      }
      await recordSettlement(fee)
      return reply(200, "fee_recorded")
    }

    const { data, error } = await admin.rpc("commerce_confirm_stripe_payment", {
      ...args,
      p_payment_ref: payment.id,
    })

    if (
      error ||
      !data ||
      typeof data !== "object" ||
      Array.isArray(data) ||
      !["confirmed", "existing"].includes(
        String(data.status),
      )
    ) {
      return reply(503, "reconciliation_required")
    }

    if (fee) await recordSettlement(fee)
    return reply(200, String(data.status))
  } catch {
    return reply(503, "unavailable")
  }
}
