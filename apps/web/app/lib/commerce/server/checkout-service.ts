import type { CommercePaymentProvider } from "../providers/payment-provider"
import type { CommerceCheckoutScope } from "./checkout-auth"

export type CheckoutRequest = Readonly<{
  variantId: string
  quantity: number
  customerEmail: string
  idempotencyKey: string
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
  | {
      status: "created"
      orderId: string
      checkoutUrl: string
    }
  | {
      status: "existing" | "uncertain" | "rejected"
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

export async function executeCommerceCheckout(
  scope: CommerceCheckoutScope,
  request: CheckoutRequest,
  repository: CheckoutRepository,
  provider: CommercePaymentProvider,
): Promise<CheckoutResult> {
  let reservation: CheckoutReservation

  try {
    reservation = await repository.prepare(scope, request)
  } catch {
    return { status: "unavailable" }
  }

  if (
    !validReservation(reservation, scope) ||
    provider.provider !== "stripe"
  ) {
    return { status: "unavailable" }
  }

  const orderId = reservation.order_id

  switch (reservation.status) {
    case "session_created":
      return { status: "existing", orderId }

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

    const result = await provider.createPaymentSession({
      context: {
        organizationId: scope.organizationId,
        providerAccountRef: scope.providerAccountRef,
        environment: "test",
      },
      orderId,
      operationKey: claimed.operation_key,
      amount: {
        amountCents: claimed.amount_cents,
        currency: "USD",
      },
    })

    if (result.status !== "accepted") {
      return { status: "uncertain", orderId }
    }

    const sessionRef = result.data.providerSessionRef
    const checkoutUrl = new URL(result.data.checkoutUrl)

    if (
      !/^cs_test_[a-zA-Z0-9_]+$/.test(sessionRef) ||
      sessionRef.length > 255 ||
      checkoutUrl.origin !== "https://checkout.stripe.com" ||
      checkoutUrl.username ||
      checkoutUrl.password
    ) {
      return { status: "uncertain", orderId }
    }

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
