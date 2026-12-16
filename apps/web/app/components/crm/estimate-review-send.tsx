"use client"

import { useState, useTransition } from "react"
import { sendEstimateReview } from "@/app/org/[slug]/estimates/review-actions"

type Props = {
  slug: string
  estimateId: string
  customerEmail: string
  isSent: boolean
}

export function EstimateReviewSend({
  slug,
  estimateId,
  customerEmail,
  isSent,
}: Props) {
  const [pending, startTransition] = useTransition()
  const [error, setError] = useState<string | null>(null)
  const [notice, setNotice] = useState<string | null>(null)
  const [result, setResult] = useState<{
    reviewUrl: string
    emailSubmitted: boolean
  } | null>(null)

  function send() {
    if (pending) return

    setNotice(null)
    setError(null)

    startTransition(async () => {
      try {
        const response = await sendEstimateReview(slug, estimateId)

        if (!response.reviewUrl) {
          setError(response.error ?? "Unable to send the estimate.")
          return
        }

        setResult({
          reviewUrl: response.reviewUrl,
          emailSubmitted: response.emailSubmitted === true,
        })
      } catch {
        setError("Unable to confirm the send request. Reload the estimate.")
      }
    })
  }

  return (
    <section className="space-y-4 rounded-xl border border-border bg-surface p-6">
      <h2 className="font-mono text-lg font-semibold text-foreground">
        Customer review
      </h2>

      <p className="wrap-break-word text-sm text-muted">
        Send a seven-day review link to {customerEmail}.
        {isSent
          ? " Sending again replaces any previous review link."
          : " Sending locks the estimate’s line items."}
      </p>

      <button
        type="button"
        disabled={pending}
        onClick={send}
        className="rounded-lg bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground disabled:opacity-50">
        {pending
          ? "Sending…"
          : isSent
            ? "Send new review link"
            : "Send estimate"}
      </button>

      {error && (
        <p role="alert" className="text-sm text-destructive">
          {error}
        </p>
      )}

      {notice && (
        <p role="status" className="text-sm text-muted">
          {notice}
        </p>
      )}

      {result && (
        <div className="space-y-3">
          <p role="status" className="text-sm text-muted">
            {result.emailSubmitted
              ? "Review link created and email submitted for delivery."
              : "Review link created. Email submission could not be confirmed. You can copy and share this link directly."}
          </p>

          <label className="block space-y-2 text-sm text-foreground">
            <span>Private review link</span>
            <input
              readOnly
              value={result.reviewUrl}
              onFocus={(event) => event.currentTarget.select()}
              className="w-full rounded-lg border border-border bg-background px-3 py-2"
            />
          </label>
        </div>
      )}
    </section>
  )
}
