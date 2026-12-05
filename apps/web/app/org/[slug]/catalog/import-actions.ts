"use server"

import { revalidatePath } from "next/cache"
import { getCatalogAccess } from "@/app/lib/catalog/access"
import { getCatalogCapacityError } from "@/app/lib/catalog/capacity-errors"

type Json = null | boolean | number | string | Json[] | { [key: string]: Json }

type ImageReservation = {
  id: string
  object_path: string
  file_extension: string
  position: number
}

export type CatalogImportResult =
  | { error: string }
  | {
      itemId: string
      images: ImageReservation[]
    }

function isJson(value: unknown, depth = 0): value is Json {
  if (depth > 20) return false

  if (
    value === null ||
    typeof value === "string" ||
    typeof value === "boolean"
  ) {
    return true
  }

  if (typeof value === "number") {
    return Number.isFinite(value)
  }

  if (Array.isArray(value)) {
    return value.every((entry) => isJson(entry, depth + 1))
  }

  return (
    typeof value === "object" &&
    value !== null &&
    Object.values(value).every((entry) => isJson(entry, depth + 1))
  )
}

function isObject(value: Json): value is { [key: string]: Json } {
  return typeof value === "object" && value !== null && !Array.isArray(value)
}

export async function importCatalogDraft(
  slug: string,
  rawTemplate: string,
  rawItem: string,
): Promise<CatalogImportResult> {
  if (
    typeof rawTemplate !== "string" ||
    typeof rawItem !== "string" ||
    new TextEncoder().encode(rawTemplate).byteLength > 131072 ||
    new TextEncoder().encode(rawItem).byteLength > 1048576
  ) {
    return { error: "The import payload is too large or invalid." }
  }

  let template: unknown
  let item: unknown

  try {
    template = JSON.parse(rawTemplate)
    item = JSON.parse(rawItem)
  } catch {
    return { error: "The import contains invalid JSON." }
  }

  if (
    !isJson(template) ||
    !isJson(item) ||
    !isObject(template) ||
    !isObject(item) ||
    !Array.isArray(item.images)
  ) {
    return { error: "The import structure is invalid." }
  }

  const expectedImages = item.images

  if (
    expectedImages.length > 20 ||
    expectedImages.some(
      (image) =>
        !isObject(image) ||
        typeof image.contentType !== "string" ||
        !["image/jpeg", "image/png", "image/webp"].includes(
          image.contentType,
        ) ||
        typeof image.sha256 !== "string" ||
        !/^[0-9a-f]{64}$/.test(image.sha256),
    )
  ) {
    return { error: "The import contains invalid image metadata." }
  }

  const { supabase, organization, canManage } = await getCatalogAccess(slug)

  if (!canManage) {
    return {
      error: "Only workspace owners and admins can import catalog items.",
    }
  }

  const { data: itemId, error } = await supabase.rpc("import_catalog_draft", {
    p_organization_id: organization.id,
    p_source: "eckert-catalog-v1",
    p_template: template,
    p_item: item,
  })

  if (error || typeof itemId !== "string") {
    console.error("Catalog draft import failed:", {
      code: error?.code,
      message: error?.message,
    })

    const capacityError = getCatalogCapacityError(error)

    if (capacityError) {
      return { error: capacityError }
    }

    if (error?.code === "23505") {
      return {
        error:
          "This workspace already contains an item with that slug. No existing item was overwritten.",
      }
    }

    if (error?.code === "42501") {
      return {
        error:
          "Workspace management access and current legal acceptance are required.",
      }
    }

    if (error?.code === "22023") {
      return {
        error:
          "The import conflicts with an earlier import or contains invalid data. Use the original unchanged package when resuming.",
      }
    }

    return {
      error:
        "Unable to import this draft. Check its fields and content before retrying.",
    }
  }

  const { data: images, error: imageError } = await supabase
    .from("catalog_item_images")
    .select("id, object_path, file_extension, position")
    .eq("organization_id", organization.id)
    .eq("item_id", itemId)
    .order("position", { ascending: true })
    .order("id", { ascending: true })

  revalidatePath(`/org/${slug}/catalog`)
  revalidatePath(`/org/${slug}/catalog/${itemId}`)

  if (imageError) {
    return {
      error:
        "The draft was saved, but image reservations could not be loaded. Retry with the same package to resume.",
    }
  }

  const reservations = images ?? []
  const extensions: Record<string, string> = {
    "image/jpeg": "jpg",
    "image/png": "png",
    "image/webp": "webp",
  }

  const galleryMatches =
    reservations.length === expectedImages.length &&
    reservations.every((reservation, index) => {
      const expected = expectedImages[index]

      return (
        expected !== undefined &&
        isObject(expected) &&
        typeof expected.contentType === "string" &&
        reservation.position === index &&
        reservation.file_extension === extensions[expected.contentType]
      )
    })

  if (!galleryMatches) {
    return {
      error:
        "This draft’s gallery differs from the import package. Review it before resuming; no gallery entries were replaced.",
    }
  }

  const validatedImages: ImageReservation[] = []

  for (const reservation of reservations) {
    if (!reservation.object_path) {
      return {
        error:
          "The draft was saved, but an image reservation has no upload path. Refresh and retry with the same package.",
      }
    }

    validatedImages.push({
      ...reservation,
      object_path: reservation.object_path,
    })
  }

  return {
    itemId,
    images: validatedImages,
  }
}
