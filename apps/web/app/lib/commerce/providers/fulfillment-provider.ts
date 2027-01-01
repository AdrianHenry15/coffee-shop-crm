import type {
  CommerceProviderResult,
  SubmitSupplierOrderInput,
  SupplierOrderResult,
} from "./types"

export interface CommerceFulfillmentProvider {
  readonly provider: string

  submitOrder(
    input: SubmitSupplierOrderInput,
  ): Promise<
    CommerceProviderResult<SupplierOrderResult>
  >
}
