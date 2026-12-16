"use client"

import { useState, useTransition } from "react"
import { useRouter } from "next/navigation"
import { beginCatalogWorkingDraft } from "@/app/org/[slug]/catalog/working-draft-actions"

export function BeginCatalogWorkingDraftButton({
  slug,
  itemId,
}: {
  slug: string
  itemId: string
}) {
  const router = useRouter()
  const [pending, startTransition] = useTransition()
  const [error, setError] = useState<string | null>(null)

  return (
    <div className="space-y-3">
      <button
        type="button"
        disabled={pending}
        onClick={() => {
          if (pending) return

          setError(null)

          startTransition(async () => {
            try {
              const result = await beginCatalogWorkingDraft(slug, itemId)

              if (result.error || !result.draftId) {
                setError(result.error ?? "Unable to open the product editor.")
                return
              }

              router.push(`/org/${slug}/catalog/${itemId}/edit`)
              router.refresh()
            } catch {
              setError("Unable to open the product editor. Please try again.")
            }
          })
        }}
        className="inline-flex min-h-11 items-center justify-center rounded-lg bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground hover:opacity-90 disabled:opacity-50">
        {pending ? "Opening editor..." : "Edit product"}
      </button>

      {error && (
        <p role="alert" className="text-sm text-destructive">
          {error}
        </p>
      )}
    </div>
  )
}
