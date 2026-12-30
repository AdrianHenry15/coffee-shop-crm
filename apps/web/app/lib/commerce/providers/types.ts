import type {
  CommerceEnvironment,
  CommerceMoney,
} from "../types"

export type CommerceProviderContext = Readonly<{
  organizationId: string
  providerAccountRef: string
  environment: CommerceEnvironment
}>

export type CommerceProviderResult<T> =
  | { status: "accepted"; data: T }
  | { status: "rejected"; code: string }
  | { status: "uncertain"; code: string }

export type CreatePaymentSessionInput = Readonly<{
  context: CommerceProviderContext
  orderId: string
  operationKey: string
  amount: CommerceMoney
}>

export type PaymentSessionResult = Readonly<{
  providerSessionRef: string
  checkoutUrl: string
}>

export type SubmitSupplierOrderInput = Readonly<{
  context: CommerceProviderContext
  orderId: string
  fulfillmentId: string
  operationKey: string
  externalProductRef: string
  externalVariantRef: string
  quantity: number
  destinationCountry: "US"
}>

export type SupplierOrderResult = Readonly<{
  providerOrderRef: string
}>
