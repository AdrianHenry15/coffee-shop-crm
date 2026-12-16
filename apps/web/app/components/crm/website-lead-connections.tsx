"use client"

import { useState, useTransition } from "react"
import { useRouter } from "next/navigation"
import {
  createWebsiteLeadConnection,
  rotateWebsiteLeadConnection,
  setWebsiteLeadConnectionEnabled,
  type WebsiteLeadActionResult,
} from "@/app/org/[slug]/settings/website-lead-actions"

type Connection = {
  id: string
  name: string
  enabled: boolean
}

type Props = {
  slug: string
  siteUrl: string
  connections: Connection[]
  formConfigured: boolean
  formEnabled: boolean
}

const secondaryButton =
  "rounded-lg border border-border px-3 py-2 text-sm font-medium text-foreground hover:bg-surface-secondary disabled:opacity-50"

export function WebsiteLeadConnections({
  slug,
  siteUrl,
  connections,
  formConfigured,
  formEnabled,
}: Props) {
  const router = useRouter()
  const [name, setName] = useState("")
  const [key, setKey] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const [rotationId, setRotationId] = useState<string | null>(null)
  const [pending, startTransition] = useTransition()

  const endpoint = `${siteUrl.replace(/\/$/, "")}/api/integrations/leads`

  function runAction(
    action: () => Promise<WebsiteLeadActionResult>,
    issuingKey = false,
  ) {
    if (pending) return

    setError(null)
    setMessage(null)

    if (issuingKey) setKey(null)

    startTransition(async () => {
      try {
        const result = await action()

        if (result.error) {
          setError(result.error)
          return
        }

        if (result.key) setKey(result.key)
        if (result.message) setMessage(result.message)

        setRotationId(null)
        router.refresh()
      } catch {
        setError("Unable to update the connection. Please try again.")
      }
    })
  }

  async function copyKey() {
    if (!key) return

    try {
      await navigator.clipboard.writeText(key)
      setError(null)
      setMessage("Website key copied.")
    } catch {
      setError("Select and copy the key manually.")
    }
  }

  return (
    <section className="space-y-5 rounded-xl border border-border bg-surface p-6">
      <header className="space-y-2">
        <h3 className="font-mono text-lg font-semibold text-foreground">
          Website inquiry connections
        </h3>

        <p className="text-sm leading-6 text-muted">
          Connect your website’s existing contact or quote forms to this
          workspace. Use a separate connection for each website or environment.
        </p>
      </header>

      {!formConfigured ? (
        <p role="status" className="text-sm text-muted">
          Save your public contact form settings above before creating a website
          connection.
        </p>
      ) : !formEnabled ? (
        <p role="status" className="text-sm text-muted">
          The workspace contact form is disabled. Enable it above when you’re
          ready to receive website inquiries.
        </p>
      ) : null}

      <form
        onSubmit={(event) => {
          event.preventDefault()

          runAction(async () => {
            const result = await createWebsiteLeadConnection(slug, name)

            if (!result.error) setName("")

            return result
          }, true)
        }}
        className="space-y-3">
        <label className="block space-y-2">
          <span className="text-sm font-medium text-foreground">
            Connection name
          </span>

          <input
            required
            maxLength={100}
            value={name}
            onChange={(event) => setName(event.target.value)}
            placeholder="Eckert website — production"
            disabled={pending || !formConfigured}
            className="w-full rounded-lg border border-border bg-background px-4 py-3 text-sm text-foreground outline-none focus:border-primary disabled:opacity-50"
          />
        </label>

        <button
          type="submit"
          disabled={pending || !formConfigured}
          className="rounded-lg bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground hover:opacity-90 disabled:opacity-50">
          {pending ? "Please wait..." : "Create connection"}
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

      {key && (
        <div className="space-y-3 rounded-xl border border-primary/30 bg-background p-4">
          <label className="block space-y-2">
            <span className="text-sm font-semibold text-foreground">
              Your new website key
            </span>

            <input
              readOnly
              value={key}
              spellCheck={false}
              autoComplete="off"
              onFocus={(event) => event.currentTarget.select()}
              className="w-full rounded-lg border border-border bg-surface px-3 py-3 font-mono text-xs text-foreground"
            />
          </label>

          <p className="text-xs leading-5 text-muted">
            Copy this key now. It cannot be retrieved later. Store it in your
            website’s server environment variables.
          </p>

          <div className="flex flex-wrap gap-3">
            <button type="button" onClick={copyKey} className={secondaryButton}>
              Copy key
            </button>

            <button
              type="button"
              onClick={() => setKey(null)}
              className={secondaryButton}>
              Dismiss key
            </button>
          </div>
        </div>
      )}

      <div className="space-y-3 border-t border-border pt-5">
        {connections.length === 0 ? (
          <p className="text-sm text-muted">
            No website inquiry connections yet.
          </p>
        ) : (
          connections.map((connection) => (
            <div
              key={connection.id}
              className="space-y-4 rounded-xl border border-border p-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div>
                  <p className="text-sm font-medium text-foreground">
                    {connection.name}
                  </p>

                  <p className="mt-1 text-xs text-muted">
                    {connection.enabled ? "Enabled" : "Disabled"}
                    {connection.enabled && !formEnabled
                      ? " · Paused while contact form is disabled"
                      : ""}
                  </p>
                </div>

                <div className="flex flex-wrap gap-2">
                  <button
                    type="button"
                    disabled={pending}
                    onClick={() =>
                      runAction(() =>
                        setWebsiteLeadConnectionEnabled(
                          slug,
                          connection.id,
                          !connection.enabled,
                        ),
                      )
                    }
                    className={secondaryButton}>
                    {connection.enabled ? "Disable" : "Enable"}
                  </button>

                  <button
                    type="button"
                    disabled={pending}
                    onClick={() => setRotationId(connection.id)}
                    className={secondaryButton}>
                    Rotate key
                  </button>
                </div>
              </div>

              {rotationId === connection.id && (
                <div className="space-y-3 border-t border-border pt-4">
                  <p className="text-sm leading-6 text-muted">
                    Replacing this key immediately stops the previous key from
                    working. You’ll need to update the website’s configuration.
                  </p>

                  <div className="flex flex-wrap gap-3">
                    <button
                      type="button"
                      disabled={pending}
                      onClick={() =>
                        runAction(
                          () =>
                            rotateWebsiteLeadConnection(slug, connection.id),
                          true,
                        )
                      }
                      className={secondaryButton}>
                      Replace key
                    </button>

                    <button
                      type="button"
                      disabled={pending}
                      onClick={() => setRotationId(null)}
                      className={secondaryButton}>
                      Cancel
                    </button>
                  </div>
                </div>
              )}
            </div>
          ))
        )}
      </div>

      <label className="block space-y-2 border-t border-border pt-5">
        <span className="text-sm font-medium text-foreground">
          Inquiry endpoint
        </span>

        <input
          readOnly
          value={endpoint}
          onFocus={(event) => event.currentTarget.select()}
          className="w-full rounded-lg border border-border bg-background px-3 py-2 font-mono text-xs text-foreground"
        />
      </label>

      <p className="text-xs leading-5 text-muted">
        Website inquiry keys are separate from catalog keys. Both the connection
        and workspace contact form must be enabled to receive inquiries.
      </p>
    </section>
  )
}
