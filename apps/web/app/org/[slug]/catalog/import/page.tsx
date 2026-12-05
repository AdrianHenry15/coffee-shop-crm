import Link from "next/link"
import { redirect } from "next/navigation"
import { getCatalogAccess } from "@/app/lib/catalog/access"
import { CatalogImport } from "@/app/components/crm/catalog/catalog-import"

export default async function CatalogImportPage({
  params,
}: {
  params: Promise<{ slug: string }>
}) {
  const { slug } = await params
  const { organization, canManage } = await getCatalogAccess(slug)

  if (!canManage) {
    redirect(`/org/${slug}/catalog`)
  }

  return (
    <div className="max-w-3xl space-y-6">
      <Link
        href={`/org/${slug}/catalog`}
        className="text-sm text-primary hover:underline">
        ← Catalog
      </Link>

      <header className="space-y-2">
        <h1 className="font-mono text-3xl font-semibold text-foreground">
          Import website catalog
        </h1>

        <p className="text-sm text-muted">
          Import products into {organization.name} as drafts for review.
        </p>
      </header>

      <CatalogImport slug={slug} />
    </div>
  )
}
