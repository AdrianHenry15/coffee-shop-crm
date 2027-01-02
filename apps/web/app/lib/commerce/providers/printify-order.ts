type PrintifyExpected = { id: string; variant: number; quantity: number; fulfillmentId: string; shopRef: string; orderRef: string }

function record(value: unknown): Record<string, unknown> | null {
  return value !== null && typeof value === "object" && !Array.isArray(value) ? value as Record<string, unknown> : null
}

function cents(value: unknown): value is number {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0 && value <= 99999999
}

export function verifiedPrintifyOrder(value: unknown, expected: PrintifyExpected) {
  const order = record(value)
  const externalId = order?.external_id ?? record(order?.metadata)?.shop_order_id
  if (!order || order.id !== expected.orderRef || String(order.shop_id) !== expected.shopRef ||
    externalId !== expected.fulfillmentId || order.status !== "fulfilled" ||
    (order.currency !== undefined && order.currency !== "USD") ||
    !Array.isArray(order.line_items) || order.line_items.length !== 1) return null
  const line = record(order.line_items[0])
  if (!line || line.product_id !== expected.id || line.variant_id !== expected.variant || line.quantity !== expected.quantity ||
    !cents(order.total_price) || !cents(order.total_shipping) || !cents(order.total_tax)) return null
  const total = order.total_price + order.total_shipping + order.total_tax
  if (!cents(total)) return null
  const shipment = Array.isArray(order.shipments) && order.shipments.length === 1 ? record(order.shipments[0]) : null
  const carrier = typeof shipment?.carrier === "string" ? shipment.carrier.trim() : ""
  const tracking = typeof shipment?.number === "string" ? shipment.number.trim() : ""
  return { cents: total, tracking: carrier && carrier.length <= 100 && tracking && tracking.length <= 255 ? { carrier, tracking } : {} }
}
