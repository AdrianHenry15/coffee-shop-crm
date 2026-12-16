"use client"

import Link from "next/link"
import { useRef, useState } from "react"
import { createClient } from "@/app/lib/supabase/client"
import { importCatalogDraft } from "@/app/org/[slug]/catalog/import-actions"

type ImportImage = {
  file: string
  sha256: string
  contentType: string
  bytes: number
  position: number
}

type ImportTemplate = Record<string, unknown> & {
  key: string
  name: string
  fields: unknown[]
}

type ImportItem = Record<string, unknown> & {
  sourceId: string
  templateKey: string
  name: string
  slug: string
  images: ImportImage[]
}

type ImportPackage = {
  templates: ImportTemplate[]
  items: ImportItem[]
  files: Map<string, File>
}

const extensions: Record<string, string> = {
  "image/jpeg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
}

const buttonClass =
  "rounded-lg bg-primary px-4 py-3 text-sm font-semibold text-primary-foreground disabled:cursor-not-allowed disabled:opacity-50"

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value)
}

async function checksum(blob: Blob) {
  const digest = await crypto.subtle.digest("SHA-256", await blob.arrayBuffer())

  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("")
}

export function CatalogImport({ slug }: { slug: string }) {
  const busyRef = useRef(false)
  const [busy, setBusy] = useState(false)
  const [prepared, setPrepared] = useState<ImportPackage | null>(null)
  const [message, setMessage] = useState("")
  const [error, setError] = useState("")
  const [completed, setCompleted] = useState(false)

  async function prepare(files: File[]) {
    if (busyRef.current) return

    busyRef.current = true
    setBusy(true)
    setPrepared(null)
    setCompleted(false)
    setError("")
    setMessage("Reading catalog package…")

    try {
      const fileMap = new Map<string, File>()

      for (const file of files) {
        const relative = file.webkitRelativePath.split("/").slice(1).join("/")

        if (!relative || fileMap.has(relative)) {
          throw new Error("Select the eckert-catalog-export folder itself.")
        }

        fileMap.set(relative, file)
      }

      const manifest = fileMap.get("crm-import.json")

      if (!manifest || manifest.size > 10 * 1024 * 1024) {
        throw new Error(
          "Choose the export folder containing crm-import.json and images.",
        )
      }

      const parsed: unknown = JSON.parse(await manifest.text())

      if (
        !isObject(parsed) ||
        parsed.format !== "coffeeshop-catalog-import" ||
        parsed.version !== 1 ||
        parsed.targetWorkspaceSlug !== slug ||
        !Array.isArray(parsed.templates) ||
        !Array.isArray(parsed.items) ||
        parsed.templates.length === 0 ||
        parsed.templates.length > 100 ||
        parsed.items.length === 0 ||
        parsed.items.length > 1000
      ) {
        throw new Error(
          "The package is invalid or belongs to a different workspace.",
        )
      }

      const templateKeys = new Set<string>()

      const templates = parsed.templates.map((value): ImportTemplate => {
        if (
          !isObject(value) ||
          typeof value.key !== "string" ||
          typeof value.name !== "string" ||
          value.kind !== "product" ||
          !Array.isArray(value.fields) ||
          value.fields.length > 50 ||
          templateKeys.has(value.key)
        ) {
          throw new Error("Invalid or duplicate catalog template.")
        }

        templateKeys.add(value.key)

        return {
          ...value,
          key: value.key,
          name: value.name,
          fields: value.fields,
        }
      })

      const sourceIds = new Set<string>()
      const slugs = new Set<string>()

      const items = parsed.items.map((value): ImportItem => {
        if (
          !isObject(value) ||
          typeof value.sourceId !== "string" ||
          typeof value.templateKey !== "string" ||
          typeof value.name !== "string" ||
          typeof value.slug !== "string" ||
          value.status !== "draft" ||
          !templateKeys.has(value.templateKey) ||
          sourceIds.has(value.sourceId) ||
          slugs.has(value.slug) ||
          !Array.isArray(value.images) ||
          value.images.length > 20
        ) {
          throw new Error("Invalid or duplicate catalog item.")
        }

        sourceIds.add(value.sourceId)
        slugs.add(value.slug)

        const images = value.images.map((image, index): ImportImage => {
          if (
            !isObject(image) ||
            typeof image.file !== "string" ||
            typeof image.sha256 !== "string" ||
            !/^[0-9a-f]{64}$/.test(image.sha256) ||
            typeof image.contentType !== "string" ||
            !extensions[image.contentType] ||
            typeof image.bytes !== "number" ||
            !Number.isInteger(image.bytes) ||
            image.bytes <= 0 ||
            image.bytes > 5 * 1024 * 1024 ||
            image.position !== index ||
            image.file !==
              `images/${image.sha256}.${extensions[image.contentType]}`
          ) {
            throw new Error(`${value.name}: invalid image metadata.`)
          }

          return {
            file: image.file,
            sha256: image.sha256,
            contentType: image.contentType,
            bytes: image.bytes,
            position: index,
          }
        })

        return {
          ...value,
          sourceId: value.sourceId,
          templateKey: value.templateKey,
          name: value.name,
          slug: value.slug,
          images,
        }
      })

      const verified = new Set<string>()

      for (const item of items) {
        for (const image of item.images) {
          if (verified.has(image.file)) continue

          const file = fileMap.get(image.file)

          if (
            !file ||
            file.size !== image.bytes ||
            (await checksum(file)) !== image.sha256
          ) {
            throw new Error(`Missing or changed image: ${image.file}`)
          }

          verified.add(image.file)
          setMessage(`Verified ${verified.size} image files…`)
        }
      }

      setPrepared({ templates, items, files: fileMap })
      setMessage(
        `Ready: ${items.length} products, ${templates.length} templates, and ${verified.size} verified image files.`,
      )
    } catch (cause) {
      setMessage("")
      setError(
        cause instanceof Error ? cause.message : "Unable to read package.",
      )
    } finally {
      busyRef.current = false
      setBusy(false)
    }
  }

  async function runImport() {
    if (busyRef.current || !prepared) return

    busyRef.current = true
    setBusy(true)
    setError("")
    setCompleted(false)

    let currentItem = ""

    try {
      const supabase = await createClient()
      const bucket = supabase.storage.from("catalog-images")
      const templates = new Map(
        prepared.templates.map((template) => [template.key, template]),
      )

      for (const [index, item] of prepared.items.entries()) {
        currentItem = item.name

        setMessage(
          `Product ${index + 1}/${prepared.items.length}: ${item.name}`,
        )

        const template = templates.get(item.templateKey)

        if (!template) {
          throw new Error("The item's template is missing.")
        }

        const result = await importCatalogDraft(
          slug,
          JSON.stringify(template),
          JSON.stringify(item),
        )

        if ("error" in result) {
          throw new Error(result.error)
        }

        for (const [imageIndex, image] of item.images.entries()) {
          const reservation = result.images[imageIndex]
          const file = prepared.files.get(image.file)

          if (!reservation || !file) {
            throw new Error("An image file or upload reservation is missing.")
          }

          setMessage(
            `Product ${index + 1}/${prepared.items.length}: ${item.name} — image ${imageIndex + 1}/${item.images.length}`,
          )

          // Existing files must match before they are accepted as complete.
          const existing = await bucket.download(reservation.object_path)

          if (!existing.error && existing.data) {
            if ((await checksum(existing.data)) !== image.sha256) {
              throw new Error(
                "An existing uploaded image differs from the package. It was not overwritten.",
              )
            }

            continue
          }

          const upload = await bucket.upload(reservation.object_path, file, {
            contentType: image.contentType,
            upsert: false,
          })

          if (upload.error) {
            // An interrupted response or concurrent retry may have succeeded.
            const recovered = await bucket.download(reservation.object_path)

            if (
              recovered.error ||
              !recovered.data ||
              (await checksum(recovered.data)) !== image.sha256
            ) {
              throw new Error(
                "Image upload could not be confirmed. Retry with the same package to resume.",
              )
            }
          }
        }
      }

      setCompleted(true)
      setMessage(
        `Imported ${prepared.items.length} draft products and completed their image uploads.`,
      )
    } catch (cause) {
      const detail = cause instanceof Error ? cause.message : "Import failed."

      setError(
        `${currentItem ? `${currentItem}: ` : ""}${detail} Completed drafts remain saved. Retry with this same unchanged package.`,
      )
    } finally {
      busyRef.current = false
      setBusy(false)
    }
  }

  return (
    <section className="space-y-5 rounded-xl border border-border bg-surface p-6">
      <p className="text-sm leading-6 text-muted">
        Select the eckert-catalog-export folder containing crm-import.json and
        its images folder. Files are verified locally before import.
      </p>

      <label className="block space-y-2">
        <span className="text-sm font-medium text-foreground">
          Catalog package folder
        </span>

        <input
          type="file"
          multiple
          disabled={busy}
          ref={(element) => {
            element?.setAttribute("webkitdirectory", "")
          }}
          onChange={(event) => {
            const files = Array.from(event.currentTarget.files ?? [])
            event.currentTarget.value = ""

            if (files.length > 0) {
              void prepare(files)
            }
          }}
          className="block w-full text-sm text-foreground"
        />
      </label>

      {message && (
        <p role="status" aria-live="polite" className="text-sm text-primary">
          {message}
        </p>
      )}

      {error && (
        <p role="alert" className="text-sm leading-6 text-destructive">
          {error}
        </p>
      )}

      {prepared && (
        <div className="space-y-4 border-t border-border pt-5">
          <p className="text-sm text-muted">
            Products will remain drafts. Keep this page open during import. You
            can resume by selecting the same package again.
          </p>

          <button
            type="button"
            disabled={busy || completed}
            onClick={() => void runImport()}
            className={buttonClass}>
            {busy
              ? "Importing…"
              : completed
                ? "Import complete"
                : "Import / resume drafts"}
          </button>
        </div>
      )}

      {completed && (
        <Link
          href={`/org/${slug}/catalog`}
          className="inline-block text-sm font-semibold text-primary hover:underline">
          Review imported drafts →
        </Link>
      )}
    </section>
  )
}
