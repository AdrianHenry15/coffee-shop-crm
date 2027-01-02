import type { CreatePaymentSessionInput, PaymentSessionResult } from "../providers/types"
import type { CommercePaymentProvider } from "../providers/payment-provider"
import type { CommerceCheckoutScope } from "./checkout-auth"

export type ShippingAddress = Readonly<{
  name: string
  line1: string
  line2: string
  city: string
  region: string
  postalCode: string
  country: "US"
}>

export type CheckoutQuote = Readonly<{
  subtotalCents: number
  shippingCents: number
  taxCents: number
  totalCents: number
}>

export class CheckoutDestinationUnavailable extends Error {}

export class CheckoutQuoteChanged extends Error {
  readonly quote: CheckoutQuote

  constructor(quote: CheckoutQuote) {
    super("Checkout quote changed")
    this.quote = quote
  }
}

export type CheckoutRequest = Readonly<{
  variantId: string
  quantity: number
  customerEmail: string
  idempotencyKey: string
  address?: ShippingAddress
  quote?: CheckoutQuote
  quoteOnly?: true
}>

export type CheckoutReservation = Readonly<{
  id: string
  organization_id: string
  storefront_id: string
  order_id: string
  operation_key: string
  provider_account_ref: string
  provider: "stripe"
  environment: "test"
  currency: "USD"
  amount_cents: number
  status: "reserved" | "uncertain" | "session_created" | "rejected"
  provider_session_ref: string | null
  retry_until: string
}>

export interface CheckoutRepository {
  prepare(
    scope: CommerceCheckoutScope,
    request: CheckoutRequest,
  ): Promise<CheckoutReservation>

  claim(
    scope: CommerceCheckoutScope,
    reservationId: string,
  ): Promise<CheckoutReservation>

  record(
    scope: CommerceCheckoutScope,
    reservationId: string,
    operationKey: string,
    providerSessionRef: string,
  ): Promise<CheckoutReservation>
}

export type CheckoutResult =
  | { status: "quote_changed"; quote: CheckoutQuote }
  | { status: "destination_unavailable" }
  | {
      status: "created"
      orderId: string
      checkoutUrl: string
    }
  | {
      status: "existing"
      orderId: string
      checkoutUrl?: string
    }
  | {
      status: "uncertain" | "rejected"
      orderId: string
    }
  | {
      status: "unavailable"
    }

function validReservation(
  reservation: CheckoutReservation,
  scope: CommerceCheckoutScope,
): boolean {
  return (
    reservation.organization_id === scope.organizationId &&
    reservation.storefront_id === scope.storefrontId &&
    reservation.provider_account_ref === scope.providerAccountRef &&
    reservation.provider === "stripe" &&
    reservation.environment === "test" &&
    reservation.currency === "USD" &&
    Number.isSafeInteger(reservation.amount_cents) &&
    reservation.amount_cents >= 50 &&
    reservation.amount_cents <= 99999999
  )
}

function sameReservation(
  a: CheckoutReservation,
  b: CheckoutReservation,
): boolean {
  return (
    a.id === b.id &&
    a.order_id === b.order_id &&
    a.operation_key === b.operation_key &&
    a.amount_cents === b.amount_cents &&
    a.retry_until === b.retry_until
  )
}

function safeCheckoutUrl(session: PaymentSessionResult): boolean {
  const url = new URL(session.checkoutUrl)
  return /^cs_test_[a-zA-Z0-9_]+$/.test(session.providerSessionRef) &&
    session.providerSessionRef.length <= 255 &&
    url.origin === "https://checkout.stripe.com" &&
    !url.username &&
    !url.password
}

export async function executeCommerceCheckout(
  scope: CommerceCheckoutScope,
  request: CheckoutRequest,
  repository: CheckoutRepository,
  provider: CommercePaymentProvider,
): Promise<CheckoutResult> {
  let reservation: CheckoutReservation

  try {
    reservation = await repository.prepare(scope, request)
  } catch (error) {
    if (error instanceof CheckoutQuoteChanged) return { status: "quote_changed", quote: error.quote }
    if (error instanceof CheckoutDestinationUnavailable) return { status: "destination_unavailable" }
    return { status: "unavailable" }
  }

  if (
    !validReservation(reservation, scope) ||
    provider.provider !== "stripe"
  ) {
    return { status: "unavailable" }
  }

  const orderId = reservation.order_id
  const input: CreatePaymentSessionInput = {
    context: {
      organizationId: scope.organizationId,
      providerAccountRef: scope.providerAccountRef,
      environment: "test",
    },
    orderId,
    operationKey: reservation.operation_key,
    amount: { amountCents: reservation.amount_cents, currency: "USD" },
  }

  switch (reservation.status) {
    case "session_created": {
      if (!provider.getOpenPaymentSession || !reservation.provider_session_ref) {
        return { status: "existing", orderId }
      }
      try {
        const session = await provider.getOpenPaymentSession(input, reservation.provider_session_ref)
        if (session.status === "accepted" && session.data.providerSessionRef === reservation.provider_session_ref &&
          safeCheckoutUrl(session.data)) {
          return { status: "existing", orderId, checkoutUrl: session.data.checkoutUrl }
        }
      } catch {
        return { status: "uncertain", orderId }
      }
      return { status: "existing", orderId }
    }

    case "uncertain":
      return { status: "uncertain", orderId }

    case "rejected":
      return { status: "rejected", orderId }

    case "reserved":
      break

    default:
      return { status: "unavailable" }
  }

  const deadline = Date.parse(reservation.retry_until)

  if (!Number.isFinite(deadline) || deadline <= Date.now()) {
    return { status: "rejected", orderId }
  }

  try {
    const claimed = await repository.claim(
      scope,
      reservation.id,
    )

    if (
      !validReservation(claimed, scope) ||
      !sameReservation(reservation, claimed) ||
      claimed.status !== "uncertain" ||
      claimed.provider_session_ref !== null
    ) {
      return { status: "uncertain", orderId }
    }

    if (deadline <= Date.now()) {
      return { status: "uncertain", orderId }
    }

    const result = await provider.createPaymentSession(input)

    if (result.status !== "accepted" || !safeCheckoutUrl(result.data)) {
      return { status: "uncertain", orderId }
    }

    const sessionRef = result.data.providerSessionRef
    const recorded = await repository.record(
      scope,
      claimed.id,
      claimed.operation_key,
      sessionRef,
    )

    if (
      !validReservation(recorded, scope) ||
      !sameReservation(claimed, recorded) ||
      recorded.status !== "session_created" ||
      recorded.provider_session_ref !== sessionRef
    ) {
      return { status: "uncertain", orderId }
    }

    return {
      status: "created",
      orderId,
      checkoutUrl: result.data.checkoutUrl,
    }
  } catch {
    return { status: "uncertain", orderId }
  }
}
