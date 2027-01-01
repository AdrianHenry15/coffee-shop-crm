import "server-only"

import { createAdminClient } from "../../supabase/admin"
import { parseCheckoutReservation } from "./checkout-reservation"
import type { CheckoutRepository } from "./checkout-service"

export function createCheckoutRepository(): CheckoutRepository {
  const admin = createAdminClient()

  return {
    async prepare(scope, request) {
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
