"use client"

import { useState, useTransition, type FormEvent } from "react"
import { useRouter } from "next/navigation"
import { saveLeadFormSettings } from "@/app/org/[slug]/settings/lead-form-actions"

type LeadForm = {
  id: string
  enabled: boolean
  title: string
}

type Props = {
  slug: string
  siteUrl: string
  initialForm: LeadForm | null
}

export function OrganizationLeadForm({ slug, siteUrl, initialForm }: Props) {
  const router = useRouter()
  const [title, setTitle] = useState(initialForm?.title ?? "Contact us")
  const [enabled, setEnabled] = useState(initialForm?.enabled ?? false)
  const [savedForm, setSavedForm] = useState(initialForm)
  const [pending, startTransition] = useTransition()
  const [error, setError] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)

  const publicUrl = savedForm ? `${siteUrl}/contact/${savedForm.id}` : null

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()

    if (pending) return

    const formData = new FormData(event.currentTarget)

    setError(null)
    setMessage(null)

    startTransition(async () => {
      try {
        const result = await saveLeadFormSettings(slug, formData)

        if (result.error || !result.form) {
          setError(result.error ?? "Unable to save contact form settings.")
          return
        }

        setSavedForm(result.form)
        setTitle(result.form.title)
        setEnabled(result.form.enabled)
        setMessage(
          result.form.enabled
            ? "Contact form enabled. You can share the link below."
            : "Contact form disabled.",
        )

        router.refresh()
      } catch {
        setError("Unable to save contact form settings. Please try again.")
      }
    })
  }

  async function copyLink() {
    if (!publicUrl) return

    try {
      await navigator.clipboard.writeText(publicUrl)
      setError(null)
      setMessage("Contact form link copied.")
    } catch {
      setError("Unable to copy automatically. Select and copy the link below.")
    }
  }

  return (
    <section className="space-y-5 rounded-xl border border-border bg-surface p-6">
      <header className="space-y-2">
        <h3 className="font-mono text-lg font-semibold text-foreground">
          Public contact form
        </h3>

        <p className="text-sm leading-relaxed text-muted">
          Let visitors send inquiries without creating an account. Submissions
          appear in your workspace as new leads and count toward your lead
          capacity.
        </p>

        <p className="text-sm text-muted">
          Current status:{" "}
          <span className="font-medium text-foreground">
            {savedForm?.enabled ? "Enabled" : "Disabled"}
          </span>
        </p>
      </header>

      <form onSubmit={handleSubmit} className="space-y-5">
        <fieldset disabled={pending} className="space-y-5">
          <legend className="sr-only">Contact form settings</legend>

          <label className="block space-y-2">
            <span className="text-sm font-medium text-foreground">
              Form title
            </span>

            <input
              name="title"
              required
              maxLength={100}
              value={title}
              onChange={(event) => setTitle(event.target.value)}
              className="w-full rounded-lg border border-border bg-background px-4 py-3 text-sm text-foreground outline-none focus:border-primary disabled:opacity-50"
            />
          </label>

          <label className="flex items-start gap-3 text-sm text-foreground">
            <input
              name="enabled"
              type="checkbox"
              value="yes"
              checked={enabled}
              onChange={(event) => setEnabled(event.target.checked)}
              className="mt-0.5 h-4 w-4 shrink-0 accent-primary"
            />

            <span>Enable the public contact form</span>
          </label>
        </fieldset>

        <button
          type="submit"
          disabled={pending}
          className="rounded-lg bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground hover:opacity-90 disabled:opacity-50">
          {pending ? "Saving..." : "Save contact form"}
        </button>
      </form>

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

      {savedForm?.enabled && publicUrl && (
        <div className="space-y-3 border-t border-border pt-5">
          <label className="block space-y-2">
            <span className="text-sm font-medium text-foreground">
              Shareable link
            </span>

            <input
              type="text"
              readOnly
              value={publicUrl}
              onFocus={(event) => event.currentTarget.select()}
              className="w-full rounded-lg border border-border bg-background px-3 py-2 text-sm text-foreground"
            />
          </label>

          <div className="flex flex-wrap gap-3">
            <button
              type="button"
              onClick={copyLink}
              className="rounded-lg border border-border px-4 py-2 text-sm font-medium text-foreground hover:bg-surface-secondary">
              Copy link
            </button>

            <a
              href={publicUrl}
              target="_blank"
              rel="noopener noreferrer"
              className="rounded-lg border border-border px-4 py-2 text-sm font-medium text-foreground hover:bg-surface-secondary">
              Open form ↗
            </a>
          </div>

          <p className="text-xs leading-relaxed text-muted">
            New inquiries are saved in Leads. Email notifications to your team
            are not enabled for this form yet.
          </p>
        </div>
      )}
    </section>
  )
}
