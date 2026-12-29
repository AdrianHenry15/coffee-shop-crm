"use server"

import { revalidatePath } from "next/cache"
import { getCatalogAccess } from "@/app/lib/catalog/access"
import { getCatalogCapacityError } from "@/app/lib/catalog/capacity-errors"
import {
  isCatalogLockContention,
  retryCatalogLock,
} from "@/app/lib/catalog/lock-retry"
import { readCatalogPricing } from "@/app/lib/catalog/pricing"
import { parseCatalogSections } from "@/app/lib/catalog/sections"
import type { CatalogAttributes } from "@/app/lib/catalog/types"

export type WorkingDraftSaveResult = {
  error?: string
  revision?: number
  published?: boolean
}

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

function validRevision(value: number) {
  return Number.isSafeInteger(value) && value > 0
}

function refreshCatalog(slug: string, itemId: string) {
  revalidatePath(`/org/${slug}/catalog`)
  revalidatePath(`/org/${slug}/catalog/${itemId}`)
  revalidatePath(`/org/${slug}/catalog/${itemId}/edit`)
}

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value)
}

function isCatalogAttributes(value: unknown): value is CatalogAttributes {
  if (!isObject(value)) return false

  return Object.values(value).every((entry) => {
    if (typeof entry === "string" || typeof entry === "boolean") {
      return true
    }

    if (typeof entry === "number") return Number.isFinite(entry)

    return (
      Array.isArray(entry) && entry.every((value) => typeof value === "string")
    )
  })
}

function parseGallery(raw: string) {
  if (
    typeof raw !== "string" ||
    new TextEncoder().encode(raw).byteLength > 65536
  ) {
    throw new Error("The gallery data is too large.")
  }

  const value: unknown = JSON.parse(raw)

  if (!Array.isArray(value) || value.length > 20) {
    throw new Error("Use up to 20 product images.")
  }

  const ids = new Set<string>()
  const images: Array<{ id: string; alt_text: string }> = []

  for (const entry of value) {
    if (
      !isObject(entry) ||
      typeof entry.id !== "string" ||
      !uuidPattern.test(entry.id) ||
      typeof entry.alt_text !== "string" ||
      entry.alt_text.length > 500
    ) {
      throw new Error("Check the gallery images and descriptions.")
    }

    const id = entry.id.toLowerCase()

    if (ids.has(id)) {
      throw new Error("The gallery contains a duplicate image.")
    }

    ids.add(id)
    images.push({ id, alt_text: entry.alt_text.trim() })
  }

  return images
}

export async function beginCatalogWorkingDraft(
  slug: string,
  itemId: string,
): Promise<{ error?: string; draftId?: string }> {
  const { supabase, organization, canManage } = await getCatalogAccess(slug)

  if (!canManage) {
    return { error: "Only workspace owners and admins can edit products." }
  }

  if (typeof itemId !== "string" || !uuidPattern.test(itemId)) {
    return { error: "Invalid product." }
  }

  const { data, error } = await supabase.rpc(
    "begin_catalog_item_working_draft",
    {
      p_organization_id: organization.id,
      p_item_id: itemId,
    },
  )

  if (error || typeof data !== "string") {
    console.error("Unable to start catalog working draft:", error)
    return {
      error: "Unable to open the product editor. Refresh and try again.",
    }
  }

  refreshCatalog(slug, itemId)
  return { draftId: data }
}

export async function saveCatalogWorkingDraft(
  slug: string,
  itemId: string,
  draftId: string,
  expectedRevision: number,
  formData: FormData,
  rawSections: string,
  rawImages: string,
  publish: boolean,
): Promise<WorkingDraftSaveResult> {
  const { supabase, organization, canManage } = await getCatalogAccess(slug)

  if (!canManage) {
    return { error: "Only workspace owners and admins can edit products." }
  }

  if (
    typeof itemId !== "string" ||
    !uuidPattern.test(itemId) ||
    typeof draftId !== "string" ||
    !uuidPattern.test(draftId) ||
    !validRevision(expectedRevision) ||
    !(formData instanceof FormData) ||
    typeof publish !== "boolean"
  ) {
    return { error: "Invalid editor request. Reload and try again." }
  }

  const pricing = readCatalogPricing(formData)

  if (!pricing.success) return { error: pricing.error }

  const name = String(formData.get("name") ?? "").trim()
  const summary = String(formData.get("summary") ?? "").trim()
  const rawAttributes = String(formData.get("attributes") ?? "{}")

  if (!name || name.length > 200) {
    return { error: "Enter a product name up to 200 characters." }
  }

  if (summary.length > 500) {
    return { error: "Keep the summary to 500 characters or fewer." }
  }

  if (new TextEncoder().encode(rawAttributes).byteLength > 131072) {
    return { error: "The custom field data is too large." }
  }

  let attributes: unknown
  let sections
  let images

  try {
    attributes = JSON.parse(rawAttributes)

    if (!isCatalogAttributes(attributes)) {
      return { error: "The custom fields contain unsupported values." }
    }

    if (
      typeof rawSections !== "string" ||
      new TextEncoder().encode(rawSections).byteLength > 524288
    ) {
      return { error: "The page content is too large." }
    }

    sections = parseCatalogSections(JSON.parse(rawSections))
    images = parseGallery(rawImages)
  } catch (error) {
    return {
      error:
        error instanceof Error
          ? error.message
          : "Check the product content and images.",
    }
  }

  const { data: item, error: itemError } = await supabase
    .from("catalog_items")
    .select("slug, template_version_id, currency, status")
    .eq("id", itemId)
    .eq("organization_id", organization.id)
    .maybeSingle()

  if (itemError || !item || item.status !== "published") {
    return { error: "This product's status changed. Reload the editor." }
  }

  const validatedAttributes = attributes

  const { data: saved, error: saveError } = await retryCatalogLock(() =>
    supabase.rpc(
      "catalog_working_draft_editor_action",
      {
        p_organization_id: organization.id,
        p_item_id: itemId,
        p_draft_id: draftId,
        p_expected_revision: expectedRevision,
        p_action: "save",
        p_payload: {
          item_data: {
            template_version_id: item.template_version_id,
            name,
            slug: item.slug,
            summary: summary || null,
            attributes: validatedAttributes,
            ...pricing.pricing,
            currency: item.currency,
          },
          sections,
          images,
        },
      },
    )
  )

  const revision =
    isObject(saved) && typeof saved.revision === "number"
      ? saved.revision
      : null

  if (saveError || revision === null || !validRevision(revision)) {
    console.error("Unable to save catalog working draft:", saveError)

    return {
      error:
        saveError?.code === "40001"
          ? "This draft changed elsewhere. Keep your unsaved changes and reopen the editor before saving."
          : isCatalogLockContention(saveError)
            ? "An image operation is still in progress. Wait briefly and save again."
            : getCatalogCapacityError(saveError) ??
              "Unable to save the draft. Check the product fields, content, and images.",
    }
  }

  refreshCatalog(slug, itemId)

  if (!publish) return { revision, published: false }

  const { data: published, error: publishError } = await retryCatalogLock(() =>
    supabase.rpc(
      "catalog_working_draft_editor_action",
      {
        p_organization_id: organization.id,
        p_item_id: itemId,
        p_draft_id: draftId,
        p_expected_revision: revision,
        p_action: "publish",
        p_payload: {},
      },
    )
  )

  if (publishError || !isObject(published) || published.item_id !== itemId) {
    console.error("Unable to publish catalog working draft:", publishError)

    // Saving already succeeded. Return its revision so the editor
    // can continue without treating its own save as a stale edit.
    return {
      revision,
      published: false,
      error:
        publishError?.code === "40001"
          ? "Your draft was saved, but the live product changed. Reload before publishing."
          : isCatalogLockContention(publishError)
            ? "Your draft was saved, but an image operation is still in progress. Try publishing again."
            : "Your draft was saved, but could not be published. Complete required fields and confirm every selected image has uploaded.",
    }
  }

  refreshCatalog(slug, itemId)
  return { revision, published: true }
}

export async function reserveCatalogWorkingDraftImage(
  slug: string,
  itemId: string,
  draftId: string,
  expectedRevision: number,
  extension: string,
): Promise<{
  error?: string
  image?: { id: string; objectPath: string }
}> {
  const { supabase, organization, canManage } = await getCatalogAccess(slug)

  if (!canManage) {
    return { error: "You do not have permission to upload product images." }
  }

  if (
    typeof itemId !== "string" ||
    !uuidPattern.test(itemId) ||
    typeof draftId !== "string" ||
    !uuidPattern.test(draftId) ||
    !validRevision(expectedRevision) ||
    !["jpg", "png", "webp"].includes(extension)
  ) {
    return { error: "Invalid image upload request." }
  }

  const { data, error } = await supabase.rpc(
    "catalog_working_draft_editor_action",
    {
      p_organization_id: organization.id,
      p_item_id: itemId,
      p_draft_id: draftId,
      p_expected_revision: expectedRevision,
      p_action: "reserve_image",
      p_payload: {
        file_extension: extension,
      },
    },
  )

  if (
    error ||
    !isObject(data) ||
    typeof data.id !== "string" ||
    typeof data.object_path !== "string" ||
    !data.object_path
  ) {
    console.error("Unable to reserve working-draft image:", error)

    return {
      error:
        error?.code === "40001"
          ? "This draft changed elsewhere. Reopen the editor before uploading."
          : getCatalogCapacityError(error) ??
            "Unable to reserve an image slot. Check your gallery and workspace limits.",
    }
  }

  return { image: { id: data.id, objectPath: data.object_path } }
}

export async function releaseCatalogWorkingDraftImage(
  slug: string,
  itemId: string,
  draftId: string,
  expectedRevision: number,
  imageId: string,
): Promise<{ error?: string }> {
  const { supabase, organization, canManage } = await getCatalogAccess(slug)

  if (!canManage) {
    return { error: "You do not have permission to manage product images." }
  }

  if (
    typeof itemId !== "string" ||
    !uuidPattern.test(itemId) ||
    typeof draftId !== "string" ||
    !uuidPattern.test(draftId) ||
    typeof imageId !== "string" ||
    !uuidPattern.test(imageId) ||
    !validRevision(expectedRevision)
  ) {
    return { error: "Invalid image removal request." }
  }

  const { data, error } = await retryCatalogLock(() =>
    supabase.rpc(
      "catalog_working_draft_editor_action",
      {
        p_organization_id: organization.id,
        p_item_id: itemId,
        p_draft_id: draftId,
        p_expected_revision: expectedRevision,
        p_action: "release_image",
        p_payload: {
          image_id: imageId,
        },
      },
    )
  )

  if (error || !isObject(data) || data.released !== true) {
    console.error("Unable to release working-draft image:", error)
    return {
      error: isCatalogLockContention(error)
        ? "The image operation is still in progress. Try removing it again."
        : "Unable to remove the unused upload.",
    }
  }

  return {}
}

export async function discardCatalogWorkingDraft(
  slug: string,
  itemId: string,
  draftId: string,
  expectedRevision: number,
): Promise<{ error?: string }> {
  const { supabase, organization, canManage } = await getCatalogAccess(slug)

  if (!canManage) {
    return { error: "Only workspace owners and admins can discard drafts." }
  }

  if (
    typeof itemId !== "string" ||
    !uuidPattern.test(itemId) ||
    typeof draftId !== "string" ||
    !uuidPattern.test(draftId) ||
    !validRevision(expectedRevision)
  ) {
    return { error: "Invalid draft request." }
  }

  const { data, error } = await retryCatalogLock(() =>
    supabase.rpc(
      "catalog_working_draft_editor_action",
      {
        p_organization_id: organization.id,
        p_item_id: itemId,
        p_draft_id: draftId,
        p_expected_revision: expectedRevision,
        p_action: "discard",
        p_payload: {},
      },
    )
  )

  if (error || !isObject(data) || data.item_id !== itemId) {
    console.error("Unable to discard catalog working draft:", error)

    return {
      error:
        error?.code === "40001"
          ? "This draft changed elsewhere. Reopen the editor before discarding."
          : isCatalogLockContention(error)
            ? "An image operation is still in progress. Try discarding again."
            : "Unable to discard the draft. Please try again.",
    }
  }

  refreshCatalog(slug, itemId)
  return {}
}
