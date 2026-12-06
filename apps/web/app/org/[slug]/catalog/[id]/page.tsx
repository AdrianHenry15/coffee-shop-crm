import Image from "next/image"
import Link from "next/link"
import { notFound } from "next/navigation"
import { getCatalogAccess } from "@/app/lib/catalog/access"
import type { CatalogAttributes, CatalogField } from "@/app/lib/catalog/types"
import { CatalogPublicationControls } from "@/app/components/crm/catalog/catalog-publication-controls"
import {
  publishCatalogItem,
  unpublishCatalogItem,
} from "../publication-actions"
import { parseCatalogSections } from "@/app/lib/catalog/sections"
import { BeginCatalogWorkingDraftButton } from "@/app/components/crm/catalog/begin-catalog-working-draft-button"

function formatAttribute(
  value: CatalogAttributes[string] | undefined,
  unit?: string,
) {
  if (value === undefined || value === "" || value === null) {
    return null
  }

  if (Array.isArray(value)) {
    return value.length > 0 ? value.join(", ") : null
  }

  if (typeof value === "boolean") {
    return value ? "Yes" : "No"
  }

  return unit ? `${value} ${unit}` : String(value)
}

export default async function CatalogItemPage({
  params,
}: {
  params: Promise<{ slug: string; id: string }>
}) {
  const { slug, id } = await params

  if (
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)
  ) {
    notFound()
  }

  const { supabase, organization, canManage } = await getCatalogAccess(slug)

  const { data: item, error: itemError } = await supabase
    .from("catalog_items")
    .select(
      "id, name, slug, summary, status, attributes, template_version_id, price_mode, price_cents, currency",
    )
    .eq("id", id)
    .eq("organization_id", organization.id)
    .maybeSingle()

  if (itemError) {
    throw new Error("Unable to load the catalog item.")
  }

  if (!item) {
    notFound()
  }

  let hasWorkingDraft = false

  if (canManage && item.status === "published") {
    const { data: workingDraft, error: workingDraftError } = await supabase
      .from("catalog_item_working_drafts")
      .select("id")
      .eq("organization_id", organization.id)
      .eq("item_id", item.id)
      .maybeSingle()

    if (workingDraftError) {
      throw new Error("Unable to check the product's working draft.")
    }

    hasWorkingDraft = Boolean(workingDraft)
  }

  const [versionResult, imagesResult, sectionsResult] = await Promise.all([
    supabase
      .from("catalog_template_versions")
      .select("fields")
      .eq("id", item.template_version_id)
      .eq("organization_id", organization.id)
      .single(),

    supabase
      .from("catalog_item_images")
      .select("id, object_path, alt_text, position, created_at")
      .eq("item_id", item.id)
      .eq("organization_id", organization.id)
      .is("working_draft_id", null)
      .order("position", { ascending: true })
      .order("created_at", { ascending: true })
      .order("id", { ascending: true }),

    supabase
      .from("catalog_item_sections")
      .select("id, title, kind, content")
      .eq("item_id", item.id)
      .eq("organization_id", organization.id)
      .order("position", { ascending: true })
      .order("id", { ascending: true }),
  ])

  if (versionResult.error || !versionResult.data) {
    throw new Error("Unable to load the item's field definitions.")
  }

  if (imagesResult.error) {
    throw new Error("Unable to load catalog images.")
  }

  if (sectionsResult.error) {
    throw new Error("Unable to load catalog content sections.")
  }

  const sections = parseCatalogSections(sectionsResult.data ?? [])

  const fields = versionResult.data.fields as unknown as CatalogField[]
  const attributes = item.attributes as CatalogAttributes

  const fieldByKey = new Map(fields.map((field) => [field.key, field]))

  const sectionFieldKeys = new Set(
    sections.flatMap((section) =>
      section.kind === "specifications" ? section.content.field_keys : [],
    ),
  )

  const remainingFields = fields.filter(
    (field) => !sectionFieldKeys.has(field.key),
  )

  const images = imagesResult.data ?? []

  const paths = images
    .map((image) => image.object_path)
    .filter((path): path is string => typeof path === "string")

  const signedUrls = new Map<string, string>()

  if (paths.length > 0) {
    const { data, error } = await supabase.storage
      .from("catalog-images")
      .createSignedUrls(paths, 3600)

    if (error) {
      console.error("Unable to load catalog image previews:", error)
    }

    for (const image of data ?? []) {
      if (image.path && image.signedUrl && !image.error) {
        signedUrls.set(image.path, image.signedUrl)
      }
    }
  }

  const missingFields = fields.filter(
    (field) =>
      field.required &&
      formatAttribute(attributes[field.key], field.unit) === null,
  )

  const price =
    item.price_cents === null
      ? null
      : new Intl.NumberFormat("en-US", {
          style: "currency",
          currency: item.currency,
        }).format(item.price_cents / 100)

  const priceLabel =
    item.price_mode === "quote"
      ? "Request a quote"
      : price
        ? `${item.price_mode === "starting_at" ? "Starting at " : ""}${price}`
        : "Price unavailable"

  return (
    <div className="space-y-4">
      <header className="space-y-4">
        <Link
          href={`/org/${slug}/catalog`}
          className="inline-flex text-sm text-primary hover:underline">
          ← Catalog
        </Link>

        <div className="grid min-w-0 gap-4 sm:grid-cols-[minmax(0,1fr)_auto] sm:items-start">
          <div className="min-w-0 space-y-2">
            <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
              <h1 className="min-w-0 wrap-break-word font-mono text-2xl font-semibold text-foreground sm:text-3xl">
                {item.name}
              </h1>

              <span className="shrink-0 rounded-full bg-primary/10 px-3 py-1 font-mono text-xs capitalize text-primary">
                {item.status === "published" ? "Live" : item.status}
              </span>
            </div>

            <p className="text-lg font-semibold text-foreground">
              {priceLabel}
            </p>
          </div>

          {canManage && (
            <div className="flex min-w-0 flex-col items-start gap-2 sm:max-w-64 sm:items-end">
              {item.status === "published" && (
                <BeginCatalogWorkingDraftButton slug={slug} itemId={item.id} />
              )}

              {item.status === "draft" && (
                <Link
                  href={`/org/${slug}/catalog/${item.id}/edit`}
                  className="inline-flex min-h-11 items-center justify-center rounded-lg border border-border px-4 py-2 text-sm font-medium text-foreground hover:bg-surface-secondary">
                  Edit draft
                </Link>
              )}

              {hasWorkingDraft && (
                <p className="text-xs text-muted">Working draft available</p>
              )}
            </div>
          )}
        </div>

        {item.summary && (
          <p className="max-w-3xl whitespace-pre-wrap wrap-break-word text-sm leading-6 text-muted">
            {item.summary}
          </p>
        )}

        <p className="text-xs leading-5 text-muted">
          Workspace preview. Public website access is configured separately.
        </p>
      </header>

      {images.length > 0 && (
        <section
          aria-label="Item images"
          className="grid min-w-0 grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-4">
          {images
            .flatMap((image) => {
              const url = image.object_path
                ? signedUrls.get(image.object_path)
                : null

              return url ? [{ ...image, url }] : []
            })
            .map((image, index) => (
              <figure
                key={image.id}
                className={`min-w-0 overflow-hidden rounded-xl border border-border bg-surface ${
                  index === 0 ? "col-span-full" : ""
                }`}>
                <div
                  className={
                    index === 0
                      ? "relative h-64 w-full sm:h-80 lg:h-96"
                      : "relative aspect-square w-full"
                  }>
                  <Image
                    src={image.url}
                    alt={image.alt_text}
                    fill
                    unoptimized
                    className={
                      index === 0
                        ? "object-contain p-4 sm:p-6"
                        : "object-contain p-3"
                    }
                  />
                </div>
              </figure>
            ))}
        </section>
      )}

      {sections.map((section) => (
        <section
          key={section.id}
          className="space-y-4 rounded-xl border border-border bg-surface p-6">
          <h2 className="font-mono text-lg font-semibold text-foreground">
            {section.title}
          </h2>

          {section.kind === "text" && (
            <p className="whitespace-pre-wrap wrap-break-word text-sm leading-relaxed text-muted">
              {section.content.text}
            </p>
          )}

          {section.kind === "list" && (
            <ul className="list-disc space-y-2 pl-5 text-sm text-muted">
              {section.content.items.map((entry, index) => (
                <li key={index} className="wrap-break-word">
                  {entry}
                </li>
              ))}
            </ul>
          )}

          {section.kind === "specifications" && (
            <dl className="divide-y divide-border">
              {section.content.field_keys.map((key) => {
                const field = fieldByKey.get(key)

                if (!field) return null

                const value = formatAttribute(attributes[key], field.unit)

                return (
                  <div
                    key={key}
                    className="grid gap-2 py-3 sm:grid-cols-3 sm:gap-6">
                    <dt className="text-sm font-medium text-foreground">
                      {field.label}
                    </dt>

                    <dd className="whitespace-pre-wrap wrap-break-word text-sm text-muted sm:col-span-2">
                      {value ??
                        (field.required
                          ? "Missing — required to publish"
                          : "—")}
                    </dd>
                  </div>
                )
              })}
            </dl>
          )}
        </section>
      ))}

      {remainingFields.length > 0 && (
        <section className="rounded-xl border border-border bg-surface p-6">
          <h2 className="font-mono text-lg font-semibold text-foreground">
            Details
          </h2>

          <dl className="mt-4 divide-y divide-border">
            {remainingFields.map((field) => {
              const value = formatAttribute(attributes[field.key], field.unit)

              return (
                <div
                  key={field.key}
                  className="grid gap-2 py-4 sm:grid-cols-3 sm:gap-6">
                  <dt className="text-sm font-medium text-foreground">
                    {field.label}
                    {field.group && (
                      <span className="mt-1 block text-xs font-normal text-muted">
                        {field.group}
                      </span>
                    )}
                  </dt>

                  <dd className="whitespace-pre-wrap wrap-break-word text-sm text-muted sm:col-span-2">
                    {value ??
                      (field.required ? "Missing — required to publish" : "—")}
                  </dd>
                </div>
              )
            })}
          </dl>
        </section>
      )}

      {canManage && item.status === "draft" && missingFields.length > 0 && (
        <p role="status" className="text-sm text-muted">
          Complete these fields before publishing:{" "}
          {missingFields.map((field) => field.label).join(", ")}.
        </p>
      )}

      {canManage &&
        (item.status === "draft" || item.status === "published") && (
          <CatalogPublicationControls
            key={item.status}
            hasWorkingDraft={hasWorkingDraft}
            status={item.status}
            editUrl={`/org/${slug}/catalog/${item.id}/edit`}
            onChangeStatus={
              item.status === "draft"
                ? publishCatalogItem.bind(null, slug, item.id)
                : unpublishCatalogItem.bind(null, slug, item.id)
            }
          />
        )}
    </div>
  )
}
