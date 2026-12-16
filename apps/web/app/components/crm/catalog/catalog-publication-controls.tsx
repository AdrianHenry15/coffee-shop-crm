"use client"

import Link from "next/link"
import { useState, useTransition } from "react"
import { useRouter } from "next/navigation"

type Props = {
  status: "draft" | "published"
  editUrl: string
  hasWorkingDraft?: boolean
  onChangeStatus: () => Promise<{ error?: string }>
}

export function CatalogPublicationControls({
  status,
  editUrl,
  hasWorkingDraft = false,
  onChangeStatus,
}: Props) {
  const router = useRouter()
  const [error, setError] = useState<string | null>(null)
  const [pending, startTransition] = useTransition()

  const offlineBlocked = status === "published" && hasWorkingDraft

  function handleStatusChange() {
    if (pending || offlineBlocked) return

    if (
      status === "published" &&
      !window.confirm(
        "Take this product offline? It will stop appearing through the website catalog connection and become a draft.",
      )
    ) {
      return
    }

    setError(null)

    startTransition(async () => {
      try {
        const result = await onChangeStatus()

        if (result.error) {
          setError(result.error)
          return
        }

        router.refresh()
      } catch {
        setError("Unable to update publication status. Please try again.")
      }
    })
  }

  return (
    <section className="space-y-4 rounded-xl border border-border bg-surface p-6">
      <div className="space-y-2">
        <h2 className="font-mono text-lg font-semibold text-foreground">
          {status === "draft" ? "Publication" : "Website availability"}
        </h2>

        <p className="text-sm text-muted">
          {status === "draft"
            ? "Save your changes before publishing. Complete all required custom fields."
            : "Use Edit product above to prepare changes while the current version stays live."}
        </p>

        {offlineBlocked && (
          <p className="text-sm text-muted">
            Publish or discard the working draft before taking this product
            offline.
          </p>
        )}
      </div>

      <div className="flex flex-wrap items-center gap-3">
        {status === "draft" && (
          <Link
            href={editUrl}
            className="rounded-lg border border-border px-4 py-3 text-sm font-medium text-foreground hover:bg-surface-secondary">
            Edit draft
          </Link>
        )}

        <button
          type="button"
          disabled={pending || offlineBlocked}
          onClick={handleStatusChange}
          className={
            status === "draft"
              ? "rounded-lg bg-primary px-4 py-3 text-sm font-medium text-primary-foreground disabled:opacity-50"
              : "rounded-lg border border-border px-4 py-3 text-sm font-medium text-foreground hover:bg-surface-secondary disabled:opacity-50"
          }>
          {pending
            ? "Updating..."
            : status === "draft"
              ? "Publish item"
              : "Take offline"}
        </button>
      </div>

      {error && (
        <p role="alert" className="text-sm text-destructive">
          {error}
        </p>
      )}
    </section>
  )
}
