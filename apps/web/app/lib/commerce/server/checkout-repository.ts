import "server-only"

import { createAdminClient } from "../../supabase/admin"
import { parseCheckoutReservation } from "./checkout-reservation"
import { parseCheckoutQuote } from "./checkout-request"
import type { CommerceCheckoutScope } from "./checkout-auth"
import { CheckoutDestinationUnavailable, CheckoutQuoteChanged, type CheckoutRepository, type CheckoutRequest } from "./checkout-service"

export async function readPhysicalCheckout(scope: CommerceCheckoutScope, request: CheckoutRequest) {
  if (!request.address) throw new Error("Shipping address required")
  const { data, error } = await createAdminClient().rpc("commerce_physical_checkout", {
    p_organization_id: scope.organizationId,
    p_storefront_id: scope.storefrontId,
    p_variant_id: request.variantId,
    p_quantity: request.quantity,
    p_customer_email: request.customerEmail,
    p_idempotency_key: request.idempotencyKey,
    p_provider_account_ref: scope.providerAccountRef,
    p_data: { address: request.address, quote: request.quote, quoteOnly: request.quoteOnly },
  })
  if (error?.message === "Shipping and tax configuration required for destination") {
    throw new CheckoutDestinationUnavailable()
  }
  if (error) throw new Error("Physical checkout unavailable")
  return data
}

export function createCheckoutRepository(): CheckoutRepository {
  const admin = createAdminClient()

  return {
    async prepare(scope, request) {
      if (request.address) {
        const data = await readPhysicalCheckout(scope, request)
        if (data && typeof data === "object" && !Array.isArray(data) && data.status === "quote_changed") {
          const quote = parseCheckoutQuote(data.quote)
          if (quote) throw new CheckoutQuoteChanged(quote)
        }
        return parseCheckoutReservation(data)
      }
      const { data, error } = await admin.rpc(
        "commerce_prepare_checkout",
        {
          p_organization_id: scope.organizationId,
          p_storefront_id: scope.storefrontId,
          p_variant_id: request.variantId,
          p_quantity: request.quantity,
          p_customer_email: request.customerEmail,
          p_idempotency_key: request.idempotencyKey,
          p_provider_account_ref: scope.providerAccountRef,
        },
      )

      if (error) {
        throw new Error("Checkout preparation unavailable")
      }

      return parseCheckoutReservation(data)
    },

    async claim(scope, reservationId) {
      const { data, error } = await admin.rpc(
        "commerce_claim_checkout",
        {
          p_organization_id: scope.organizationId,
          p_storefront_id: scope.storefrontId,
          p_reservation_id: reservationId,
          p_provider_account_ref: scope.providerAccountRef,
        },
      )

      if (error) {
        throw new Error("Checkout claim unavailable")
      }

      return parseCheckoutReservation(data)
    },

    async record(
      scope,
      reservationId,
      operationKey,
      providerSessionRef,
    ) {
      const { data, error } = await admin.rpc(
        "commerce_record_checkout_session",
        {
          p_organization_id: scope.organizationId,
          p_storefront_id: scope.storefrontId,
          p_reservation_id: reservationId,
          p_operation_key: operationKey,
          p_provider_account_ref: scope.providerAccountRef,
          p_provider_session_ref: providerSessionRef,
        },
      )

      if (error) {
        throw new Error("Checkout recording unavailable")
      }

      return parseCheckoutReservation(data)
    },
  }
}
