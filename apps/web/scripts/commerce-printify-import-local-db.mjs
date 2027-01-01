import fs from "node:fs"
import path from "node:path"
import { createHash } from "node:crypto"
import { execFileSync } from "node:child_process"

const root =
  "D:/TGS-Engineering/COFFEE-COMMERCE-002/printify"

const shops = [
  { id: "30311812", name: "Third Generation Studios" },
  { id: "30312428", name: "Anjin Iso" },
  { id: "30312433", name: "Molly's Specialty Sweets" },
]

function uuid(key) {
  const bytes = createHash("sha256")
    .update(`tgssc-commerce-local:${key}`)
    .digest()
    .subarray(0, 16)

  bytes[6] = (bytes[6] & 0x0f) | 0x50
  bytes[8] = (bytes[8] & 0x3f) | 0x80

  const hex = bytes.toString("hex")

  return [
    hex.slice(0, 8),
    hex.slice(8, 12),
    hex.slice(12, 16),
    hex.slice(16, 20),
    hex.slice(20),
  ].join("-")
}

function validRef(value) {
  if (
    typeof value !== "string" ||
    !/^[a-zA-Z0-9_-]{1,80}$/.test(value)
  ) {
    throw new Error("Invalid supplier reference")
  }

  return value
}

function validImage(value) {
  try {
    const url = new URL(value)

    return (
      url.protocol === "https:" &&
      !url.username &&
      !url.password &&
      (
        url.hostname === "printify.com" ||
        url.hostname.endsWith(".printify.com")
      ) &&
      value.length <= 1000
    )
  } catch {
    return false
  }
}

const payload = {
  organizationId: uuid("organization"),
  storefrontId: uuid("storefront"),
  templateId: uuid("merchandise-template"),
  templateVersionId: uuid("merchandise-template-v1"),
  suppliers: [],
}

for (const shop of shops) {
  const source = JSON.parse(
    fs.readFileSync(
      path.join(root, shop.id, "printify-catalog.json"),
      "utf8"
    )
  )

  if (
    source.provider !== "printify" ||
    source.shopId !== shop.id ||
    !Array.isArray(source.products)
  ) {
    throw new Error("Invalid Printify inventory export")
  }

  const supplier = {
    id: uuid(`supplier:${shop.id}`),
    name: shop.name,
    accountRef: shop.id,
    products: [],
  }

  for (const product of source.products) {
    const productRef = validRef(product.externalProductRef)
    const key = `${shop.id}:${productRef}`

    const item = {
      id: uuid(`product:${key}`),
      catalogItemId: uuid(`catalog:${key}`),
      externalProductRef: productRef,
      title: product.title,
      slug: `printify-${shop.id}-${productRef}`.toLowerCase(),
      variants: [],
    }

    for (const variant of product.variants) {
      if (!variant.enabled) continue

      const variantRef = validRef(variant.externalVariantRef)
      const variantKey = `${key}:${variantRef}`

      if (
        !Number.isSafeInteger(variant.retailPriceCents) ||
        variant.retailPriceCents < 0 ||
        !Number.isSafeInteger(variant.costCents) ||
        variant.costCents < 0
      ) {
        throw new Error("Missing or invalid variant pricing")
      }

      const images = (product.images ?? [])
        .filter(image =>
          validImage(image.url) &&
          (image.variantIds ?? [])
            .some(id => String(id) === variantRef)
        )
        .slice(0, 6)
        .map(image => image.url)

      item.variants.push({
        id: uuid(`variant:${variantKey}`),
        mappingId: uuid(`mapping:${variantKey}`),
        externalVariantRef: variantRef,

        sku: `PF-${uuid(`sku:${variantKey}`)}`,

        name: variant.title,
        priceCents: variant.retailPriceCents,
        costCents: variant.costCents,

        attributes: {
          brand: shop.name,
          supplier: "printify",
          supplierSku: String(variant.sku ?? ""),
          supplierAvailable: variant.available === true,
          blueprintId: product.blueprintId,
          printProviderId: product.printProviderId,
          mockupUrls: images,
        },
      })
    }

    supplier.products.push(item)
  }

  payload.suppliers.push(supplier)
}

const encoded = Buffer.from(
  JSON.stringify(payload),
  "utf8"
).toString("base64")

const sql = `
BEGIN;

DO $import$
DECLARE
    data jsonb :=
        convert_from(
            decode('${encoded}', 'base64'),
            'UTF8'
        )::jsonb;

    org uuid := (data->>'organizationId')::uuid;
    storefront uuid := (data->>'storefrontId')::uuid;
    template uuid := (data->>'templateId')::uuid;
    version uuid := (data->>'templateVersionId')::uuid;

    supplier jsonb;
    product jsonb;
    variant jsonb;

BEGIN

    INSERT INTO public.organizations (
        id, name, slug
    )
    VALUES (
        org,
        'TGSSC Supply Co.',
        'tgssc-supply-co-local'
    )
    ON CONFLICT (id) DO NOTHING;

    IF FOUND THEN
        UPDATE public.organization_subscriptions
        SET plan_id = 'pro',
            status = 'active'
        WHERE organization_id = org;
    END IF;

    INSERT INTO public.commerce_storefronts (
        id, organization_id, name, slug
    )
    VALUES (
        storefront,
        org,
        'TGSSC Supply Co.',
        'tgssc-supply-co'
    )
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.catalog_templates (
        id, organization_id, name, kind
    )
    VALUES (
        template,
        org,
        'Print-on-Demand Merchandise',
        'product'
    )
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.catalog_template_versions (
        id, organization_id, template_id,
        version_number, fields
    )
    VALUES (
        version, org, template, 1, '[]'::jsonb
    )
    ON CONFLICT (id) DO NOTHING;

    IF FOUND THEN
        UPDATE public.catalog_template_versions
        SET status = 'active'
        WHERE id = version;
    END IF;

    FOR supplier IN
        SELECT value
        FROM jsonb_array_elements(data->'suppliers')
    LOOP

        INSERT INTO public.commerce_suppliers (
            id, organization_id, provider,
            name, external_account_ref
        )
        VALUES (
            (supplier->>'id')::uuid,
            org,
            'printify',
            supplier->>'name',
            supplier->>'accountRef'
        )
        ON CONFLICT (id) DO NOTHING;

        FOR product IN
            SELECT value
            FROM jsonb_array_elements(supplier->'products')
        LOOP

            INSERT INTO public.catalog_items (
                id, organization_id, template_version_id,
                name, slug
            )
            VALUES (
                (product->>'catalogItemId')::uuid,
                org,
                version,
                product->>'title',
                product->>'slug'
            )
            ON CONFLICT (id) DO NOTHING;

            INSERT INTO public.commerce_products (
                id, organization_id,
                storefront_id, catalog_item_id
            )
            VALUES (
                (product->>'id')::uuid,
                org,
                storefront,
                (product->>'catalogItemId')::uuid
            )
            ON CONFLICT (id) DO NOTHING;

            FOR variant IN
                SELECT value
                FROM jsonb_array_elements(product->'variants')
            LOOP

                INSERT INTO public.commerce_variants (
                    id, organization_id, product_id,
                    sku, name, fulfillment_type,
                    price_cents, attributes
                )
                VALUES (
                    (variant->>'id')::uuid,
                    org,
                    (product->>'id')::uuid,
                    variant->>'sku',
                    variant->>'name',
                    'print_on_demand',
                    (variant->>'priceCents')::bigint,
                    variant->'attributes'
                )
                ON CONFLICT (id) DO NOTHING;

                INSERT INTO public.commerce_supplier_skus (
                    id, organization_id,
                    supplier_id, variant_id,
                    external_product_ref,
                    external_variant_ref,
                    unit_cost_cents
                )
                VALUES (
                    (variant->>'mappingId')::uuid,
                    org,
                    (supplier->>'id')::uuid,
                    (variant->>'id')::uuid,
                    product->>'externalProductRef',
                    variant->>'externalVariantRef',
                    (variant->>'costCents')::bigint
                )
                ON CONFLICT (id) DO NOTHING;

            END LOOP;
        END LOOP;
    END LOOP;

END;
$import$;

COMMIT;

SELECT
    'Storefronts' AS resource,
    count(*) AS total
FROM public.commerce_storefronts
WHERE organization_id = '${payload.organizationId}'

UNION ALL

SELECT 'Suppliers', count(*)
FROM public.commerce_suppliers
WHERE organization_id = '${payload.organizationId}'

UNION ALL

SELECT 'Products', count(*)
FROM public.commerce_products
WHERE organization_id = '${payload.organizationId}'

UNION ALL

SELECT 'Variants', count(*)
FROM public.commerce_variants
WHERE organization_id = '${payload.organizationId}'

UNION ALL

SELECT 'Supplier mappings', count(*)
FROM public.commerce_supplier_skus
WHERE organization_id = '${payload.organizationId}';
`

const output = execFileSync(
  "docker.exe",
  [
    "exec", "-i",
    "supabase_db_tgs-crm-commerce-002",
    "psql", "-X",
    "-U", "postgres",
    "-d", "postgres",
    "-v", "ON_ERROR_STOP=1",
  ],
  {
    input: sql,
    encoding: "utf8",
    windowsHide: true,
  }
)

console.log(output)
console.log("Organization ID:", payload.organizationId)
console.log("Storefront ID:", payload.storefrontId)
console.log("TGSSC Supply Co. inventory imported locally.")
