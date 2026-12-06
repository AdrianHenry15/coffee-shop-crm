import Link from "next/link"
import { redirect } from "next/navigation"
import { getCatalogAccess } from "@/app/lib/catalog/access"
import { parseCatalogSections } from "@/app/lib/catalog/sections"
import type { CatalogAttributes, CatalogField } from "@/app/lib/catalog/types"
import type { InitialCatalogItem } from "@/app/components/crm/catalog/catalog-item-form"
import { BeginCatalogWorkingDraftButton } from "@/app/components/crm/catalog/begin-catalog-working-draft-button"
import { CatalogWorkingDraftEditor } from "@/app/components/crm/catalog/catalog-working-draft-editor"

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value)
}

function isAttributes(value: unknown): value is CatalogAttributes {
  if (!isObject(value)) return false

  return Object.values(value).every((entry) => {
    if (typeof entry === "string" || typeof entry === "boolean") return true
    if (typeof entry === "number") return Number.isFinite(entry)

    return (
      Array.isArray(entry) && entry.every((value) => typeof value === "string")
    )
  })
}

function readItem(value: unknown): InitialCatalogItem {
  if (!isObject(value)) {
    throw new Error("Unable to read the working draft.")
  }

  const priceMode = value.price_mode
  const priceCents = value.price_cents

  if (
    typeof value.template_version_id !== "string" ||
    typeof value.name !== "string" ||
    typeof value.slug !== "string" ||
    (value.summary !== null && typeof value.summary !== "string") ||
    !isAttributes(value.attributes) ||
    !["quote", "fixed", "starting_at"].includes(String(priceMode)) ||
    (priceCents !== null &&
      (typeof priceCents !== "number" ||
        !Number.isSafeInteger(priceCents) ||
        priceCents < 0))
  ) {
    throw new Error("The working draft contains invalid product data.")
  }

  return {
    templateVersionId: value.template_version_id,
    name: value.name,
    slug: value.slug,
    summary: value.summary ?? "",
    attributes: value.attributes,
    priceMode:
      priceMode === "fixed" || priceMode === "starting_at"
        ? priceMode
        : "quote",
    priceCents,
  }
}

function readImages(value: unknown) {
  if (!Array.isArray(value) || value.length > 20) {
    throw new Error("Unable to read the working draft gallery.")
  }

  const images: Array<{
    id: string
    objectPath: string
    altText: string
  }> = []

  for (const entry of value) {
    if (
      !isObject(entry) ||
      typeof entry.id !== "string" ||
      typeof entry.object_path !== "string" ||
      typeof entry.alt_text !== "string"
    ) {
      throw new Error("The working draft contains invalid image data.")
    }

    images.push({
      id: entry.id,
      objectPath: entry.object_path,
      altText: entry.alt_text,
    })
  }

  return images
}

export async function CatalogWorkingDraftPage({
  slug,
  itemId,
}: {
  slug: string
  itemId: string
}) {
  const { supabase, organization, canManage } = await getCatalogAccess(slug)
  const detailUrl = `/org/${slug}/catalog/${itemId}`

  if (!canManage) redirect(`/org/${slug}/catalog`)

  const { data: draft, error: draftError } = await supabase
    .from("catalog_item_working_drafts")
    .select("id, revision, item_data, sections, images")
    .eq("organization_id", organization.id)
    .eq("item_id", itemId)
    .maybeSingle()

  if (draftError) {
    throw new Error("Unable to load the product's working draft.")
  }

  if (!draft) {
    return (
      <div className="max-w-3xl space-y-6">
        <Link href={detailUrl} className="text-sm text-primary hover:underline">
          ← Product
        </Link>

        <h1 className="font-mono text-3xl font-semibold text-foreground">
          Edit published product
        </h1>

        <p className="text-sm text-muted">
          Start a working draft. The current product stays live while you edit.
        </p>

        <BeginCatalogWorkingDraftButton slug={slug} itemId={itemId} />
      </div>
    )
  }

  if (!Number.isSafeInteger(draft.revision) || draft.revision < 1) {
    throw new Error("Unable to read the working draft revision.")
  }

  const initialItem = readItem(draft.item_data)
  const sections = parseCatalogSections(draft.sections)
  const images = readImages(draft.images)

  const { data: version, error: versionError } = await supabase
    .from("catalog_template_versions")
    .select("id, template_id, fields")
    .eq("id", initialItem.templateVersionId)
    .eq("organization_id", organization.id)
    .single()

  if (versionError || !version) {
    throw new Error("Unable to load the product template version.")
  }

  const { data: template, error: templateError } = await supabase
    .from("catalog_templates")
    .select("name, kind")
    .eq("id", version.template_id)
    .eq("organization_id", organization.id)
    .single()

  if (templateError || !template) {
    throw new Error("Unable to load the product template.")
  }

  const records = new Map<string, { objectPath: string; isStaged: boolean }>()

  if (images.length > 0) {
    const { data: imageRows, error: imageError } = await supabase
      .from("catalog_item_images")
      .select("id, object_path, working_draft_id")
      .eq("organization_id", organization.id)
      .eq("item_id", itemId)
      .in(
        "id",
        images.map((image) => image.id),
      )

    if (imageError) {
      throw new Error("Unable to load working draft images.")
    }

    for (const image of imageRows ?? []) {
      if (
        image.object_path &&
        (image.working_draft_id === null || image.working_draft_id === draft.id)
      ) {
        records.set(image.id, {
          objectPath: image.object_path,
          isStaged: image.working_draft_id === draft.id,
        })
      }
    }
  }

  const signedUrls = new Map<string, string>()
  const paths = [...records.values()].map((image) => image.objectPath)

  if (paths.length > 0) {
    const { data: previews, error: previewError } = await supabase.storage
      .from("catalog-images")
      .createSignedUrls(paths, 3600)

    if (previewError) {
      console.error("Unable to create working draft previews:", previewError)
    }

    for (const preview of previews ?? []) {
      if (preview.path && preview.signedUrl && !preview.error) {
        signedUrls.set(preview.path, preview.signedUrl)
      }
    }
  }

  return (
    <CatalogWorkingDraftEditor
      key={draft.id}
      slug={slug}
      itemId={itemId}
      draftId={draft.id}
      initialRevision={draft.revision}
      initialItem={initialItem}
      template={{
        versionId: version.id,
        name: template.name,
        kind: template.kind,
        fields: version.fields as unknown as CatalogField[],
      }}
      initialSections={sections}
      initialImages={images.map((image) => {
        const record = records.get(image.id)

        return {
          id: image.id,
          objectPath: record?.objectPath ?? image.objectPath,
          altText: image.altText,
          url: record ? (signedUrls.get(record.objectPath) ?? null) : null,
          isStaged: record?.isStaged ?? false,
        }
      })}
    />
  )
}
