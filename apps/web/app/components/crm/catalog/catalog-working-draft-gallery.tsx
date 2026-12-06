"use client"

import Image from "next/image"
import { useRef, useState } from "react"

export type WorkingDraftGalleryImage = {
  id: string
  objectPath: string
  altText: string
  url: string | null
  isStaged: boolean
}

type Props = {
  images: WorkingDraftGalleryImage[]
  disabled: boolean
  onChange: (images: WorkingDraftGalleryImage[]) => void
  onUpload: (files: File[]) => Promise<void>
  onRefresh: () => Promise<void>
}

const buttonClass =
  "rounded-lg border border-border px-3 py-2 text-sm font-medium text-foreground hover:bg-surface-secondary disabled:opacity-50"

function ImagePreview({ image }: { image: WorkingDraftGalleryImage }) {
  const [failed, setFailed] = useState(false)

  return (
    <div className="relative aspect-video bg-background">
      {image.url && !failed ? (
        <Image
          src={image.url}
          alt={image.altText}
          fill
          unoptimized
          sizes="(max-width: 640px) 100vw, 400px"
          onError={() => setFailed(true)}
          className="object-contain"
        />
      ) : (
        <div className="flex h-full items-center justify-center p-4 text-center text-sm text-muted">
          Preview unavailable. Use Refresh previews to try again.
        </div>
      )}
    </div>
  )
}

export function CatalogWorkingDraftGallery({
  images,
  disabled,
  onChange,
  onUpload,
  onRefresh,
}: Props) {
  const inputRef = useRef<HTMLInputElement>(null)

  function move(index: number, direction: -1 | 1) {
    const next = [...images]
    const destination = index + direction
    const current = next[index]
    const other = next[destination]

    if (disabled || !current || !other) return

    next[index] = other
    next[destination] = current
    onChange(next)
  }

  return (
    <section className="space-y-5 rounded-xl border border-border bg-surface p-6">
      <header className="flex flex-wrap items-start justify-between gap-3">
        <div className="space-y-2">
          <h2 className="font-mono text-lg font-semibold text-foreground">
            Product images
          </h2>
          <p className="text-sm text-muted">
            JPEG, PNG, or WebP. Up to 20 images, 5 MB each.
          </p>
          <p className="text-xs text-muted">
            Gallery changes appear on the website when you publish.
          </p>
        </div>

        <span className="font-mono text-xs text-muted">{images.length}/20</span>
      </header>

      <input
        ref={inputRef}
        type="file"
        multiple
        accept="image/jpeg,image/png,image/webp"
        disabled={disabled || images.length >= 20}
        aria-label="Choose product images"
        className="sr-only"
        onChange={(event) => {
          const files = Array.from(event.currentTarget.files ?? [])
          event.currentTarget.value = ""

          if (files.length > 0) void onUpload(files)
        }}
      />

      <div className="flex flex-wrap gap-3">
        <button
          type="button"
          disabled={disabled || images.length >= 20}
          onClick={() => inputRef.current?.click()}
          className={buttonClass}>
          Add images
        </button>

        {images.length > 0 && (
          <button
            type="button"
            disabled={disabled}
            onClick={() => void onRefresh()}
            className={buttonClass}>
            Refresh previews
          </button>
        )}
      </div>

      <div className="grid gap-5 sm:grid-cols-2">
        {images.map((image, index) => (
          <article
            key={image.id}
            className="overflow-hidden rounded-xl border border-border">
            <ImagePreview
              key={`${image.id}:${image.url ?? ""}`}
              image={image}
            />

            <div className="space-y-4 p-4">
              <div className="flex flex-wrap gap-2">
                {index === 0 && (
                  <span className="rounded-full bg-primary/10 px-3 py-1 text-xs font-medium text-primary">
                    Primary image
                  </span>
                )}

                {image.isStaged && (
                  <span className="rounded-full border border-border px-3 py-1 text-xs text-muted">
                    Draft upload
                  </span>
                )}
              </div>

              <label className="block space-y-2">
                <span className="text-sm font-medium text-foreground">
                  Image description
                </span>
                <input
                  value={image.altText}
                  disabled={disabled}
                  maxLength={500}
                  placeholder="Describe what the image shows"
                  onChange={(event) =>
                    onChange(
                      images.map((entry) =>
                        entry.id === image.id
                          ? { ...entry, altText: event.target.value }
                          : entry,
                      ),
                    )
                  }
                  className="w-full rounded-lg border border-border bg-background px-3 py-2 text-sm text-foreground"
                />
              </label>

              <div className="flex flex-wrap gap-2">
                {index > 0 && (
                  <button
                    type="button"
                    disabled={disabled}
                    onClick={() =>
                      onChange([
                        image,
                        ...images.filter((entry) => entry.id !== image.id),
                      ])
                    }
                    className={buttonClass}>
                    Make primary
                  </button>
                )}

                <button
                  type="button"
                  disabled={disabled || index === 0}
                  onClick={() => move(index, -1)}
                  className={buttonClass}>
                  Move up
                </button>

                <button
                  type="button"
                  disabled={disabled || index === images.length - 1}
                  onClick={() => move(index, 1)}
                  className={buttonClass}>
                  Move down
                </button>

                <button
                  type="button"
                  disabled={disabled}
                  onClick={() =>
                    onChange(images.filter((entry) => entry.id !== image.id))
                  }
                  className={buttonClass}>
                  Remove from draft
                </button>
              </div>
            </div>
          </article>
        ))}
      </div>
    </section>
  )
}
