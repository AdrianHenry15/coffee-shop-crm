import type {
  CommerceProviderResult,
  CreatePaymentSessionInput,
  PaymentSessionResult,
} from "./types"

export interface CommercePaymentProvider {
  readonly provider: string

  getOpenPaymentSession?(
    input: CreatePaymentSessionInput,
    providerSessionRef: string,
  ): Promise<CommerceProviderResult<PaymentSessionResult>>

  createPaymentSession(
    input: CreatePaymentSessionInput,
  ): Promise<
    CommerceProviderResult<PaymentSessionResult>
  >
}
