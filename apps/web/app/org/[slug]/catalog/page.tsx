import { ProductCarousel } from "@/app/components/crm/product-carousel"
import { Package } from "lucide-react"
import Link from "next/link"
import { getCatalogAccess } from "@/app/lib/catalog/access"

export default async function CatalogPage({
  params,
}: {
  params: Promise<{ slug: string }>
}) {
  const { slug } = await params
  const { supabase, organization, canManage } = await getCatalogAccess(slug)

  const { data: items, error } = await supabase
    .from("catalog_items")
    .select("id, name, slug, status, price_mode, price_cents, currency, catalog_item_images(object_path, position, working_draft_id)")
    .eq("organization_id", organization.id)
    .order("created_at", { ascending: false })

  if (error) {
    throw new Error("Unable to load the catalog.")
  }

  const covers = new Map<string, string>()
  for (const item of items ?? []) {
    const cover = item.catalog_item_images
      .filter(image => !image.working_draft_id)
      .sort((a,b) => a.position - b.position)[0]?.object_path
    if (cover) covers.set(item.id, cover)
  }
  const previews = new Map<string, string>()
  if (covers.size) {
    const { data } = await supabase.storage.from("catalog-images").createSignedUrls([...covers.values()], 3600)
    for (const image of data ?? []) {
      if (image.path && image.signedUrl && !image.error) previews.set(image.path, image.signedUrl)
    }
  }

  return (
    <div className="space-y-8">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div className="space-y-2">
          <p className="font-mono text-xs font-medium uppercase tracking-widest text-primary">
            Products & services
          </p>

          <h1 className="font-mono text-3xl font-semibold text-foreground">
            Catalog
          </h1>

          <p className="text-sm text-muted">
            Manage the products and services offered by {organization.name}.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-3">
          <Link
            data-tour="catalog-templates"
            href={`/org/${slug}/catalog/templates`}
            className="rounded-lg border border-border bg-surface px-4 py-3 text-sm font-medium text-foreground hover:bg-surface-secondary">
            Templates
          </Link>

          {canManage && (
            <Link
              data-tour="catalog-create"
              href={`/org/${slug}/catalog/new`}
              className="rounded-lg bg-primary px-4 py-3 text-sm font-medium text-primary-foreground">
              New item
            </Link>
          )}

          {canManage && (
            <Link
              data-tour="catalog-connections"
              href={`/org/${slug}/catalog/connections`}
              className="rounded-lg border border-border bg-surface px-4 py-3 text-sm font-medium text-foreground hover:bg-surface-secondary">
              Website connections
            </Link>
          )}
        </div>
      </header>

      {!items?.length ? (
        <section
          data-tour="catalog-list"
          className="rounded-xl border border-dashed border-border bg-surface p-8 text-center">
          <h2 className="font-mono text-lg font-semibold text-foreground">
            Your catalog starts with a template
          </h2>

          <p className="mt-2 text-sm text-muted">
            Define the fields your products or services need, such as
            dimensions, power source, service area, or duration.
          </p>

          <Link
            href={`/org/${slug}/catalog/templates`}
            className="mt-5 inline-flex text-sm font-semibold text-primary hover:underline">
            View catalog templates →
          </Link>
        </section>
      ) : (
        <section data-tour="catalog-list">
          <ProductCarousel items={items.map(item => {
            const image = previews.get(covers.get(item.id) ?? "")
            const href = `/org/${slug}/catalog/${item.id}`
            return {
              id: item.id,
              name: item.name,
              status: item.status,
              card: <>
                <Link href={href} className="merch-image" aria-label={item.name}>
                  {image ? (
                    // eslint-disable-next-line @next/next/no-img-element
                    <img src={image} alt="" loading="lazy" />
                  ) : <Package size={48} strokeWidth={1.2} />}
                </Link>
                <div className="flex-1 space-y-2 p-5">
                  <p className="merch-label capitalize text-muted">{item.status}</p>
                  <h3 className="line-clamp-2 text-xl font-semibold" title={item.name}><Link href={href} className="hover:text-primary">{item.name}</Link></h3>
                  <p className="min-h-7 text-lg font-semibold text-primary">
                    {item.price_mode === "quote" ? "By quote" : item.price_cents !== null &&
                      `${item.price_mode === "starting_at" ? "From " : ""}${new Intl.NumberFormat("en-US", {style:"currency",currency:item.currency}).format(item.price_cents / 100)}`}
                  </p>
                  <p className="text-sm text-muted">{item.slug}</p>
                </div>
                {canManage && item.status === "draft" && <Link href={`${href}/edit`} className="mx-5 mb-5 rounded-xl bg-primary p-3 text-center text-primary-foreground">Edit draft</Link>}
              </>,
            }
          })} />
        </section>
      )}
    </div>
  )
}
