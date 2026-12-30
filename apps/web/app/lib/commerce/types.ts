export type CommerceCurrency = "USD"

export type CommerceFulfillmentType =
  | "digital"
  | "print_on_demand"
  | "manual"

export type CommerceProductStatus =
  | "draft"
  | "active"
  | "archived"

export type CommerceAvailability =
  | "available"
  | "unavailable"
  | "out_of_stock"

export type CommerceOrderStatus =
  | "draft"
  | "pending"
  | "confirmed"
  | "completed"
  | "cancelled"

export type CommercePaymentStatus =
  | "pending"
  | "processing"
  | "succeeded"
  | "failed"
  | "cancelled"
  | "partially_refunded"
  | "refunded"

export type CommerceEntitlementStatus =
  | "pending"
  | "active"
  | "revoked"
  | "expired"

export type CommerceMoney = Readonly<{
  amountCents: number
  currency: CommerceCurrency
}>

export type CommerceDraftOrderRequest = Readonly<{
  organizationId: string
  storefrontId: string
  variantId: string
  quantity: number
  customerEmail: string
  idempotencyKey: string
}>

export type CommerceOrderTotals = Readonly<{
  subtotalCents: number
  shippingCents: number
  taxCents: number
  discountCents: number
  totalCents: number
  currency: CommerceCurrency
}>

export type CommerceValidationResult<T> =
  | { success: true; data: T }
  | { success: false; error: string }

export type CommerceEnvironment = "test"

export type CommerceOutboxOperation =
  | "create_payment_session"
  | "submit_supplier_order"
  | "activate_digital_entitlement"
  | "send_order_notification"
