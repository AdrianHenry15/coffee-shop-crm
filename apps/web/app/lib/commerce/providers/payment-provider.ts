import type {
  CommerceProviderResult,
  CreatePaymentSessionInput,
  PaymentSessionResult,
} from "./types"

export interface CommercePaymentProvider {
  readonly provider: string

  createPaymentSession(
    input: CreatePaymentSessionInput,
  ): Promise<
    CommerceProviderResult<PaymentSessionResult>
  >
}
