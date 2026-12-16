"use client"

import { useState, useTransition } from "react"
import { revokePartner } from "../actions"

type RevokePartnerButtonProps = {
  organizationId: string
  organizationName: string
}

export function RevokePartnerButton({
  organizationId,
  organizationName,
}: RevokePartnerButtonProps) {
  const [confirming, setConfirming] = useState(false)
  const [pending, startTransition] = useTransition()
  const [error, setError] = useState<string | null>(null)

  function handleRevoke() {
    setError(null)

    startTransition(async () => {
      const result = await revokePartner(organizationId)

      if (result.error) {
        setError(result.error)
        return
      }

      setConfirming(false)
    })
  }

  return (
    <div className="space-y-3">
      {!confirming ? (
        <button
          type="button"
          onClick={() => setConfirming(true)}
          className="rounded-md border border-destructive/50 px-4 py-2 text-sm font-medium text-destructive hover:bg-destructive/10">
          Revoke legacy benefits
        </button>
      ) : (
        <div className="space-y-3 rounded-lg border border-destructive/40 p-4">
          <h3 className="font-semibold text-destructive">
            Confirm legacy benefit revocation
          </h3>

          <p className="text-sm text-muted">
            Revoke legacy Partner benefits for{" "}
            <strong>{organizationName}</strong>?
          </p>

          <p className="text-sm text-muted">
            This removes the legacy capacity benefits and clears their
            maintenance window. CRM access will follow the workspace’s other
            valid entitlements.
          </p>

          <div className="flex flex-wrap gap-3">
            <button
              type="button"
              onClick={handleRevoke}
              disabled={pending}
              className="rounded-md bg-destructive px-4 py-2 text-sm font-medium text-destructive-foreground disabled:opacity-50">
              {pending ? "Revoking..." : "Confirm Revocation"}
            </button>

            <button
              type="button"
              onClick={() => setConfirming(false)}
              disabled={pending}
              className="rounded-md border border-border px-4 py-2 text-sm">
              Cancel
            </button>
          </div>
        </div>
      )}

      {error && (
        <p role="alert" className="text-sm text-destructive">
          {error}
        </p>
      )}
    </div>
  )
}
