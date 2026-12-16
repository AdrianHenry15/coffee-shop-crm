"use client"

import { useRef, useState, useTransition } from "react"
import { useRouter } from "next/navigation"
import { createPlatformWorkspace } from "./create-actions"

const inputClass =
  "w-full rounded-lg border border-border bg-background px-4 py-3 text-sm text-foreground outline-none focus:border-primary focus:ring-2 focus:ring-primary/15 disabled:opacity-50"

export function CreateWorkspaceForm({ timezones }: { timezones: string[] }) {
  const router = useRouter()
  const [pending, startTransition] = useTransition()
  const [error, setError] = useState<string | null>(null)
  const submitting = useRef(false)

  const request = useRef<{
    id: string
    payload: string
  } | null>(null)

  return (
    <form
      className="space-y-6"
      onSubmit={(event) => {
        event.preventDefault()

        if (submitting.current) return

        const formData = new FormData(event.currentTarget)

        const payload = JSON.stringify({
          name: String(formData.get("name") ?? "").trim(),
          slug: String(formData.get("slug") ?? "").trim(),
          email: String(formData.get("email") ?? "")
            .trim()
            .toLowerCase(),
          timezone: String(formData.get("timezone") ?? "").trim(),
        })

        if (request.current?.payload !== payload) {
          request.current = {
            id: crypto.randomUUID(),
            payload,
          }
        }

        formData.set("requestId", request.current.id)

        submitting.current = true
        setError(null)

        startTransition(async () => {
          try {
            const result = await createPlatformWorkspace(formData)

            if (result.error) {
              setError(result.error)
              return
            }

            if (result.redirectTo) {
              router.replace(result.redirectTo)
              router.refresh()
            }
          } catch {
            setError(
              "Unable to confirm workspace creation. Retry without changing the details.",
            )
          } finally {
            submitting.current = false
          }
        })
      }}>
      <fieldset disabled={pending} className="space-y-5">
        <legend className="sr-only">Client workspace details</legend>

        <label className="block space-y-2">
          <span className="text-sm font-medium text-foreground">
            Business name
          </span>

          <input
            name="name"
            required
            maxLength={100}
            autoComplete="organization"
            placeholder="Client business name"
            className={inputClass}
          />
        </label>

        <label className="block space-y-2">
          <span className="text-sm font-medium text-foreground">
            Workspace URL name
          </span>

          <input
            name="slug"
            required
            maxLength={60}
            pattern="[a-z0-9]+(-[a-z0-9]+)*"
            autoCapitalize="none"
            autoCorrect="off"
            spellCheck={false}
            placeholder="client-business"
            aria-describedby="workspace-slug-description"
            className={inputClass}
          />

          <span
            id="workspace-slug-description"
            className="block text-xs leading-5 text-muted">
            Use lowercase letters, numbers, and hyphens. This becomes the
            workspace’s address inside CoffeeShop.
          </span>
        </label>

        <label className="block space-y-2">
          <span className="text-sm font-medium text-foreground">
            Business contact email
          </span>

          <input
            name="email"
            type="email"
            required
            maxLength={254}
            autoComplete="section-client email"
            aria-describedby="workspace-email-description"
            className={inputClass}
          />

          <span
            id="workspace-email-description"
            className="block text-xs leading-5 text-muted">
            This is business contact information. Saving it does not create an
            account, send an invitation, or assign workspace ownership.
          </span>
        </label>

        <label className="block space-y-2">
          <span className="text-sm font-medium text-foreground">
            Business timezone
          </span>

          <select
            name="timezone"
            required
            defaultValue="America/New_York"
            className={inputClass}>
            {timezones.map((timezone) => (
              <option key={timezone} value={timezone}>
                {timezone.replaceAll("_", " ")}
              </option>
            ))}
          </select>
        </label>
      </fieldset>

      <div className="rounded-xl border border-border bg-surface-secondary p-4">
        <p className="text-sm leading-6 text-muted">
          Your account becomes this workspace’s initial owner. The workspace
          starts on Free. You can prepare its data and invite the client when
          ready.
        </p>
      </div>

      {error && (
        <p role="alert" className="text-sm text-destructive">
          {error}
        </p>
      )}

      <button
        type="submit"
        disabled={pending}
        className="rounded-lg bg-primary px-5 py-3 text-sm font-semibold text-primary-foreground hover:opacity-90 disabled:opacity-50">
        {pending ? "Creating workspace..." : "Create client workspace"}
      </button>
    </form>
  )
}
