import Link from "next/link"
import { revalidatePath } from "next/cache"
import { redirect, notFound } from "next/navigation"
import { createClient } from "../../../lib/supabase/server"

type Variant = {
  id: string
  name: string
  sku: string
  status: string
  priceCents: number
  costCents: number | null
  attributes: {
    brand?: string
    supplierSku?: string
    supplierAvailable?: boolean
    mockupUrls?: string[]
  }
}

type Product = {
  id: string
  name: string
  status: string
  storefront: string
  variants: Variant[]
}

type Dashboard = {
  storefronts: number
  suppliers: number
  orders: number
  products: Product[]
}

const money = (cents: number) =>
  new Intl.NumberFormat("en-US", {
    style: "currency",
    currency: "USD",
  }).format(cents / 100)

function safeImage(value: unknown) {
  if (typeof value !== "string") return undefined

  try {
    const url = new URL(value)

    if (
      url.protocol === "https:" &&
      !url.username &&
      !url.password &&
      (
        url.hostname === "printify.com" ||
        url.hostname.endsWith(".printify.com")
      )
    ) {
      return url.href
    }
  } catch {
    return undefined
  }

  return undefined
}

export default async function CommercePage({
  params,
}: {
  params: Promise<{ slug: string }>
}) {
  const { slug } = await params
  const client = await createClient()

  const { data: auth } = await client.auth.getUser()

  if (!auth.user) redirect("/login")

  const { data, error } = await client.rpc(
    "commerce_get_dashboard",
    { p_slug: slug },
  )

  if (error || !data) notFound()

  const dashboard = data as unknown as Dashboard

  const variantCount = dashboard.products.reduce(
    (total, product) => total + product.variants.length,
    0,
  )

  async function updatePrice(form: FormData) {
    "use server"

    const variantId = form.get("variantId")
    const price = form.get("price")

    if (
      typeof variantId !== "string" ||
      typeof price !== "string" ||
      !/^\d{1,6}(\.\d{1,2})?$/.test(price)
    ) {
      throw new Error("Invalid price")
    }

    const [whole, fraction = ""] = price.split(".")

    const cents =
      Number(whole) * 100 +
      Number(fraction.padEnd(2, "0"))

    const client = await createClient()

    const { data, error } = await client.rpc(
      "commerce_update_draft_price",
      {
        p_slug: slug,
        p_variant_id: variantId,
        p_price_cents: cents,
      },
    )

    if (error || data !== true) {
      throw new Error("Price update unavailable")
    }

    revalidatePath(`/org/${slug}/commerce`)
  }

  const metrics = [
    ["Products", dashboard.products.length],
    ["Variants", variantCount],
    ["Suppliers", dashboard.suppliers],
    ["Orders", dashboard.orders],
  ] as const

  return (
    <main className="mx-auto max-w-7xl space-y-8 p-4 md:p-8">

      <header className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 className="text-3xl font-semibold tracking-tight">
            Commerce
          </h1>
          <p className="mt-1 text-sm opacity-70">
            Products, pricing and fulfillment
          </p>
        </div>

        <Link
          href={`/org/${slug}/catalog`}
          className="rounded-lg border px-4 py-2 text-sm font-medium"
        >
          Open catalog
        </Link>
      </header>

      <section className="grid grid-cols-2 gap-3 lg:grid-cols-4">
        {metrics.map(([name, value]) => (
          <div
            key={name}
            className="rounded-xl border p-5"
          >
            <p className="text-sm opacity-70">{name}</p>
            <p className="mt-2 text-3xl font-semibold">
              {value}
            </p>
          </div>
        ))}
      </section>

      <section className="space-y-4">
        <h2 className="text-xl font-semibold">
          Merchandise
        </h2>

        {dashboard.products.map(product => {
          const image = product.variants
            .flatMap(v => v.attributes.mockupUrls ?? [])
            .map(safeImage)
            .find(Boolean)

          const brand = product.variants[0]?.attributes.brand

          return (
            <article
              key={product.id}
              className="overflow-hidden rounded-xl border"
            >
              <div className="flex flex-col gap-5 p-5 sm:flex-row">

                <div className="flex h-40 w-full shrink-0 items-center justify-center overflow-hidden rounded-lg bg-neutral-100 sm:w-40">
                  {image ? (
                    // eslint-disable-next-line @next/next/no-img-element
                    <img
                      src={image}
                      alt={product.name}
                      loading="lazy"
                      referrerPolicy="no-referrer"
                      className="h-full w-full object-contain"
                    />
                  ) : (
                    <span className="text-sm text-neutral-500">
                      No mockup
                    </span>
                  )}
                </div>

                <div className="flex-1 space-y-2">
                  <span className="text-xs uppercase tracking-wide opacity-60">
                    {brand ?? product.storefront}
                  </span>

                  <h3 className="text-lg font-semibold">
                    {product.name}
                  </h3>

                  <div className="flex flex-wrap gap-2 text-xs">
                    <span className="rounded-full border px-3 py-1">
                      {product.status}
                    </span>
                    <span className="rounded-full border px-3 py-1">
                      {product.variants.length} variants
                    </span>
                  </div>
                </div>
              </div>

              <details className="border-t">
                <summary className="cursor-pointer px-5 py-3 text-sm font-medium">
                  Manage variants and pricing
                </summary>

                <div className="overflow-x-auto">
                  <table className="w-full text-left text-sm">
                    <thead>
                      <tr className="border-t opacity-70">
                        <th className="p-3">Variant</th>
                        <th className="p-3">Cost</th>
                        <th className="p-3">Retail</th>
                        <th className="p-3">Margin</th>
                        <th className="p-3">Supplier</th>
                      </tr>
                    </thead>

                    <tbody>
                      {product.variants.map(variant => {
                        const markup =
                          variant.costCents !== null &&
                          variant.priceCents > 0
                            ? (
                                (variant.priceCents -
                                  variant.costCents) /
                                variant.priceCents
                              ) * 100
                            : null

                        return (
                          <tr
                            key={variant.id}
                            className="border-t"
                          >
                            <td className="p-3 font-medium">
                              {variant.name}
                            </td>

                            <td className="p-3">
                              {variant.costCents !== null
                                ? money(variant.costCents)
                                : "—"}
                            </td>

                            <td className="p-3">
                              {product.status === "draft" &&
                              variant.status === "draft" ? (
                                <form
                                  action={updatePrice}
                                  className="flex items-center gap-2"
                                >
                                  <input
                                    type="hidden"
                                    name="variantId"
                                    value={variant.id}
                                  />

                                  <input
                                    name="price"
                                    aria-label={`Retail price for ${variant.name}`}
                                    defaultValue={(
                                      variant.priceCents / 100
                                    ).toFixed(2)}
                                    inputMode="decimal"
                                    required
                                    className="w-24 rounded-md border bg-transparent px-2 py-1"
                                  />

                                  <button
                                    type="submit"
                                    className="rounded-md bg-neutral-900 px-3 py-1 text-white"
                                  >
                                    Save
                                  </button>
                                </form>
                              ) : money(variant.priceCents)}
                            </td>

                            <td className="p-3">
                              {markup !== null
                                ? `${markup.toFixed(1)}%`
                                : "—"}
                            </td>

                            <td className="p-3">
                              {variant.attributes.supplierAvailable
                                ? "Available"
                                : "Unavailable"}
                            </td>
                          </tr>
                        )
                      })}
                    </tbody>
                  </table>
                </div>
              </details>
            </article>
          )
        })}

        {dashboard.products.length === 0 && (
          <div className="rounded-xl border p-8 text-center">
            No Commerce products yet.
          </div>
        )}
      </section>

      <p className="text-xs opacity-60">
        Margins exclude shipping, taxes, processing fees
        and other expenses. Supplier availability reflects
        the last imported catalog.
      </p>

    </main>
  )
}
