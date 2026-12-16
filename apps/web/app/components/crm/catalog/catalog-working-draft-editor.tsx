"use client"

import Link from "next/link"
import { useEffect, useRef, useState } from "react"
import { useRouter } from "next/navigation"
import {
  CatalogItemForm,
  type InitialCatalogItem,
  type TemplateOption,
} from "@/app/components/crm/catalog/catalog-item-form"
import {
  CatalogWorkingDraftContent,
  editableDraftSections,
  serializeDraftSections,
} from "@/app/components/crm/catalog/catalog-working-draft-content"
import {
  CatalogWorkingDraftGallery,
  type WorkingDraftGalleryImage,
} from "@/app/components/crm/catalog/catalog-working-draft-gallery"
import type { CatalogSection } from "@/app/lib/catalog/sections"
import type { CreateCatalogItemResult } from "@/app/lib/catalog/types"
import { createClient } from "@/app/lib/supabase/client"
import { optimizeCatalogImage } from "@/app/lib/catalog/optimize-image"
import {
  discardCatalogWorkingDraft,
  releaseCatalogWorkingDraftImage,
  reserveCatalogWorkingDraftImage,
  saveCatalogWorkingDraft,
} from "@/app/org/[slug]/catalog/working-draft-actions"

type Props = {
  slug: string
  itemId: string
  draftId: string
  initialRevision: number
  initialItem: InitialCatalogItem
  template: TemplateOption
  initialSections: CatalogSection[]
  initialImages: WorkingDraftGalleryImage[]
}

type BusyState = "save" | "publish" | "upload" | "previews" | "discard" | null

const extensions: Record<string, string> = {
  "image/jpeg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
}

function DraftActions({ formId, busy }: { formId: string; busy: BusyState }) {
  return (
    <div className="flex flex-wrap gap-3">
      <button
        type="submit"
        form={formId}
        name="intent"
        value="save"
        disabled={busy !== null}
        className="rounded-lg border border-border px-4 py-3 text-sm font-semibold text-foreground hover:bg-surface-secondary disabled:opacity-50">
        {busy === "save" ? "Saving..." : "Save draft"}
      </button>

      <button
        type="submit"
        form={formId}
        name="intent"
        value="publish"
        disabled={busy !== null}
        className="rounded-lg bg-primary px-4 py-3 text-sm font-semibold text-primary-foreground hover:opacity-90 disabled:opacity-50">
        {busy === "publish" ? "Publishing..." : "Publish changes"}
      </button>
    </div>
  )
}

export function CatalogWorkingDraftEditor({
  slug,
  itemId,
  draftId,
  initialRevision,
  initialItem,
  template,
  initialSections,
  initialImages,
}: Props) {
  const router = useRouter()
  const revisionRef = useRef(initialRevision)
  const busyRef = useRef(false)
  const imagesRef = useRef(initialImages)
  const removedUploadIds = useRef(new Set<string>())

  const [images, setImages] = useState(initialImages)
  const [sections, setSections] = useState(() =>
    editableDraftSections(initialSections),
  )
  const [busy, setBusy] = useState<BusyState>(null)
  const [dirty, setDirty] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)

  const formId = `catalog-working-draft-${draftId}`
  const catalogUrl = `/org/${slug}/catalog`
  const detailUrl = `${catalogUrl}/${itemId}`

  useEffect(() => {
    if (!dirty && busy === null) return

    function handleBeforeUnload(event: BeforeUnloadEvent) {
      event.preventDefault()
    }

    window.addEventListener("beforeunload", handleBeforeUnload)

    return () => window.removeEventListener("beforeunload", handleBeforeUnload)
  }, [dirty, busy])

  function replaceImages(next: WorkingDraftGalleryImage[]) {
    imagesRef.current = next
    setImages(next)
  }

  function changeImages(next: WorkingDraftGalleryImage[]) {
    const nextIds = new Set(next.map((image) => image.id))

    for (const image of imagesRef.current) {
      if (image.isStaged && !nextIds.has(image.id)) {
        removedUploadIds.current.add(image.id)
      }
    }

    for (const image of next) {
      removedUploadIds.current.delete(image.id)
    }

    replaceImages(next)
    setDirty(true)
    setMessage(null)
  }

  async function releaseRemovedUploads() {
    let failed = false

    for (const imageId of [...removedUploadIds.current]) {
      try {
        const result = await releaseCatalogWorkingDraftImage(
          slug,
          itemId,
          draftId,
          revisionRef.current,
          imageId,
        )

        if (result.error) {
          failed = true
        } else {
          removedUploadIds.current.delete(imageId)
        }
      } catch {
        failed = true
      }
    }

    return failed
  }

  async function save(formData: FormData): Promise<CreateCatalogItemResult> {
    if (busyRef.current) {
      return { error: "Wait for the current operation to finish." }
    }

    let rawSections: string

    try {
      rawSections = serializeDraftSections(sections)
    } catch (validationError) {
      return {
        error:
          validationError instanceof Error
            ? validationError.message
            : "Check the page content.",
      }
    }

    const publish = formData.get("intent") === "publish"

    busyRef.current = true
    setBusy(publish ? "publish" : "save")
    setError(null)
    setMessage(null)

    try {
      const result = await saveCatalogWorkingDraft(
        slug,
        itemId,
        draftId,
        revisionRef.current,
        formData,
        rawSections,
        JSON.stringify(
          imagesRef.current.map((image) => ({
            id: image.id,
            alt_text: image.altText,
          })),
        ),
        publish,
      )

      if (typeof result.revision === "number") {
        revisionRef.current = result.revision
        setDirty(false)
      }

      if (result.published) {
        removedUploadIds.current.clear()
        router.push(detailUrl)
        router.refresh()
        return { itemId }
      }

      if (typeof result.revision === "number") {
        const cleanupFailed = await releaseRemovedUploads()

        setMessage(
          cleanupFailed
            ? "Draft saved. Some unused uploads could not be released."
            : "Draft saved. The current website version remains live.",
        )
      }

      if (result.error) return { error: result.error }

      return { itemId }
    } catch {
      return {
        error:
          "Unable to confirm the save. Your changes remain in this editor. Check your connection before trying again.",
      }
    } finally {
      busyRef.current = false
      setBusy(null)
    }
  }

  async function discard() {
    if (busyRef.current) return

    if (
      !window.confirm(
        "Discard this working draft and any unsaved changes? The current live product will stay unchanged.",
      )
    ) {
      return
    }

    busyRef.current = true
    setBusy("discard")
    setError(null)
    setMessage(null)

    try {
      const result = await discardCatalogWorkingDraft(
        slug,
        itemId,
        draftId,
        revisionRef.current,
      )

      if (result.error) {
        setError(result.error)
        return
      }

      removedUploadIds.current.clear()
      setDirty(false)
      router.push(detailUrl)
      router.refresh()
    } catch {
      setError(
        "Unable to confirm whether the draft was discarded. Reopen the editor to check.",
      )
    } finally {
      busyRef.current = false
      setBusy(null)
    }
  }

  async function upload(files: File[]) {
    if (busyRef.current || files.length === 0) return

    setError(null)
    setMessage(null)

    if (imagesRef.current.length + files.length > 20) {
      setError("Use up to 20 images in the product gallery.")
      return
    }

    for (const file of files) {
      if (!extensions[file.type] || file.size === 0 || file.size > 5242880) {
        setError(`${file.name}: choose a JPEG, PNG, or WebP image up to 5 MB.`)
        return
      }
    }

    busyRef.current = true
    setBusy("upload")

    let uploaded = 0

    try {
      const supabase = await createClient()

      for (const file of files) {
        const optimized = await optimizeCatalogImage(file)
        const extension = extensions[optimized.type]

        if (!extension || optimized.size === 0 || optimized.size > 5242880) {
          throw new Error(`${file.name}: the optimized image is invalid.`)
        }

        const reservation = await reserveCatalogWorkingDraftImage(
          slug,
          itemId,
          draftId,
          revisionRef.current,
          extension,
        )

        if (!reservation.image) {
          throw new Error(
            reservation.error ?? `${file.name}: unable to reserve an image.`,
          )
        }

        const image = reservation.image

        const { error: uploadError } = await supabase.storage
          .from("catalog-images")
          .upload(image.objectPath, optimized, {
            contentType: optimized.type,
            upsert: false,
          })

        if (uploadError) {
          // The response may have been interrupted after storing the file.
          // Release its reservation through the guarded cleanup workflow.
          removedUploadIds.current.add(image.id)

          try {
            const released = await releaseCatalogWorkingDraftImage(
              slug,
              itemId,
              draftId,
              revisionRef.current,
              image.id,
            )

            if (!released.error) {
              removedUploadIds.current.delete(image.id)
            }
          } catch {
            // Retain the ID so a later successful save can retry cleanup.
          }

          throw new Error(`${file.name}: upload failed. Please try again.`)
        }

        const { data: preview } = await supabase.storage
          .from("catalog-images")
          .createSignedUrl(image.objectPath, 3600)

        replaceImages([
          ...imagesRef.current,
          {
            id: image.id,
            objectPath: image.objectPath,
            altText: "",
            url: preview?.signedUrl ?? null,
            isStaged: true,
          },
        ])

        uploaded += 1
        setDirty(true)
      }

      setMessage(
        `Added ${uploaded} image${uploaded === 1 ? "" : "s"}. Save the draft to keep these gallery changes.`,
      )
    } catch (uploadError) {
      const detail =
        uploadError instanceof Error
          ? uploadError.message
          : "Unable to upload images."

      setError(
        uploaded > 0
          ? `${uploaded} image${uploaded === 1 ? "" : "s"} added. ${detail}`
          : detail,
      )
    } finally {
      busyRef.current = false
      setBusy(null)
    }
  }

  async function refreshPreviews() {
    if (busyRef.current || imagesRef.current.length === 0) return

    busyRef.current = true
    setBusy("previews")
    setError(null)

    try {
      const supabase = await createClient()
      const current = imagesRef.current

      const { data, error: signingError } = await supabase.storage
        .from("catalog-images")
        .createSignedUrls(
          current.map((image) => image.objectPath),
          3600,
        )

      if (signingError) throw signingError

      const urls = new Map<string, string>()

      for (const image of data ?? []) {
        if (image.path && image.signedUrl && !image.error) {
          urls.set(image.path, image.signedUrl)
        }
      }

      replaceImages(
        current.map((image) => ({
          ...image,
          url: urls.get(image.objectPath) ?? null,
        })),
      )
    } catch {
      setError("Unable to refresh image previews. Please try again.")
    } finally {
      busyRef.current = false
      setBusy(null)
    }
  }

  return (
    <div className="max-w-4xl space-y-6">
      <header className="space-y-4">
        <Link
          href={catalogUrl}
          onClick={(event) => {
            if (
              busyRef.current ||
              (dirty &&
                !window.confirm("Leave without saving your latest changes?"))
            ) {
              event.preventDefault()
            }
          }}
          className="text-sm text-primary hover:underline">
          ← Catalog
        </Link>

        <div className="flex flex-wrap items-start justify-between gap-4">
          <div className="space-y-2">
            <h1 className="font-mono text-3xl font-semibold text-foreground">
              Edit product
            </h1>
            <p className="text-sm text-muted">{initialItem.name}</p>
          </div>

          <DraftActions formId={formId} busy={busy} />
        </div>

        <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-primary/30 bg-primary/5 p-4">
          <div className="space-y-1">
            <p className="text-sm font-semibold text-foreground">
              Current version remains live
            </p>
            <button
              type="button"
              disabled={busy !== null}
              onClick={() => void discard()}
              className="text-sm font-medium text-muted underline underline-offset-4 hover:text-foreground disabled:opacity-50">
              {busy === "discard" ? "Discarding..." : "Discard draft"}
            </button>
            <p className="text-sm text-muted">
              {dirty
                ? "You have unsaved changes."
                : "Publish changes when your draft is ready."}
            </p>
          </div>

          <Link
            href={detailUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="text-sm font-medium text-primary hover:underline">
            View current version ↗
          </Link>
        </div>
      </header>

      {busy === "upload" && (
        <p role="status" className="text-sm text-muted">
          Uploading images…
        </p>
      )}

      {error && (
        <p role="alert" className="text-sm text-destructive">
          {error}
        </p>
      )}

      {message && (
        <p role="status" className="text-sm text-primary">
          {message}
        </p>
      )}

      <div
        onChangeCapture={() => {
          setDirty(true)
          setMessage(null)
        }}>
        <CatalogItemForm
          formId={formId}
          templates={[template]}
          initialItem={initialItem}
          returnUrl={catalogUrl}
          disabled={busy !== null}
          readOnlySlug
          stayOnSave
          onSave={save}
          footer={<DraftActions formId={formId} busy={busy} />}>
          <CatalogWorkingDraftGallery
            images={images}
            disabled={busy !== null}
            onChange={changeImages}
            onUpload={upload}
            onRefresh={refreshPreviews}
          />

          <CatalogWorkingDraftContent
            sections={sections}
            fields={template.fields}
            disabled={busy !== null}
            onChange={(next) => {
              setSections(next)
              setDirty(true)
              setMessage(null)
            }}
          />
        </CatalogItemForm>
      </div>
    </div>
  )
}
