import fs from "node:fs"
import path from "node:path"

const token = process.env.PRINTIFY_API_TOKEN
const shopId = process.env.PRINTIFY_SHOP_ID

const root =
  "D:/TGS-Engineering/COFFEE-COMMERCE-002/printify/" + (shopId ?? "unselected")

if (!token) {
  throw new Error("PRINTIFY_API_TOKEN is required")
}

async function get(endpoint) {
  const response = await fetch(
    `https://api.printify.com/v1/${endpoint}`,
    {
      method: "GET",
      redirect: "error",
      headers: {
        Authorization: `Bearer ${token}`,
        "User-Agent": "TGS Coffeeshop Commerce",
        Accept: "application/json",
      },
      signal: AbortSignal.timeout(30000),
    },
  )

  if (!response.ok) {
    throw new Error(
      `Printify API returned HTTP ${response.status}`
    )
  }

  return response.json()
}

const shops = await get("shops.json")

if (!Array.isArray(shops)) {
  throw new Error("Invalid Printify shop response")
}

if (!shopId) {
  console.table(
    shops.map(shop => ({
      id: shop.id,
      title: shop.title,
      channel: shop.sales_channel,
    }))
  )

  process.exit(0)
}

if (
  !/^\d+$/.test(shopId) ||
  !shops.some(shop => String(shop.id) === shopId)
) {
  throw new Error("Configured Printify shop unavailable")
}

const products = []
let page = 1

while (page <= 500) {
  const response = await get(
    `shops/${shopId}/products.json?page=${page}`
  )

  if (!Array.isArray(response.data)) {
    throw new Error("Invalid product response")
  }

  products.push(...response.data)

  if (!response.next_page_url) {
    break
  }

  if (page === 500) {
    throw new Error("Catalog pagination limit exceeded")
  }

  page++
}

const normalized = products.map(product => ({
  provider: "printify",
  shopId,
  externalProductRef: String(product.id),
  title: product.title,
  description: product.description,
  blueprintId: product.blueprint_id,
  printProviderId: product.print_provider_id,
  visible: product.visible === true,

  variants: (product.variants ?? []).map(variant => ({
    externalVariantRef: String(variant.id),
    sku: variant.sku,
    title: variant.title,
    costCents: Number.isSafeInteger(variant.cost)
      ? variant.cost : null,
    retailPriceCents: Number.isSafeInteger(variant.price)
      ? variant.price : null,
    enabled: variant.is_enabled === true,
    available: variant.is_available === true,
    options: variant.options ?? [],
  })),

  images: (product.images ?? []).map(image => ({
    url: image.src,
    variantIds: image.variant_ids ?? [],
    position: image.position,
    isDefault: image.is_default === true,
  })),
}))

const rows = normalized.flatMap(product =>
  product.variants
    .filter(variant => variant.enabled)
    .map(variant => ({
      product: product.title,
      variant: variant.title,
      sku: variant.sku,
      costCents: variant.costCents,
      retailCents: variant.retailPriceCents,

      grossSpreadCents:
        variant.costCents !== null &&
        variant.retailPriceCents !== null
          ? variant.retailPriceCents - variant.costCents
          : null,

      available: variant.available,
      externalProductRef: product.externalProductRef,
      externalVariantRef: variant.externalVariantRef,
    }))
)

fs.mkdirSync(root, { recursive: true })

fs.writeFileSync(
  path.join(root, "printify-catalog.json"),
  JSON.stringify({
    importedAt: new Date().toISOString(),
    provider: "printify",
    shopId,
    products: normalized,
  }, null, 2),
)

fs.writeFileSync(
  path.join(root, "printify-variants.json"),
  JSON.stringify(rows, null, 2),
)

console.log("=== PRINTIFY CATALOG IMPORTED ===")
console.log("Products:", normalized.length)
console.log("Enabled variants:", rows.length)
console.log(
  "Available variants:",
  rows.filter(row => row.available).length
)

console.table(rows.map(row => ({
  Product: row.product,
  Variant: row.variant,
  SKU: row.sku,
  Cost: row.costCents !== null
    ? (row.costCents / 100).toFixed(2) : "Unknown",
  Retail: row.retailCents !== null
    ? (row.retailCents / 100).toFixed(2) : "Unknown",
  Available: row.available,
})))

console.log("Catalog directory:", root)
console.log("No products published or orders submitted.")
