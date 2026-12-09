"use client"

import { useRef, useState, useTransition } from "react"
import { grantManagedPartner, revokeManagedPartner } from "./managed-partner-actions"

const inputClass = "w-full rounded-md border border-foreground/20 bg-background px-3 py-2"

export function ManagedPartnerGrantForm({ organizationId }: { organizationId: string }) {
  const [pending, startTransition] = useTransition()
  const [error, setError] = useState<string | null>(null)
  const request = useRef<{ id: string; payload: string } | null>(null)

  return (
    <form
      className="space-y-3"
      onSubmit={(event) => {
        event.preventDefault()
        if (pending) return
        const form = event.currentTarget
        const data = new FormData(form)
        const payload = JSON.stringify([...data])
        if (request.current?.payload !== payload) {
          request.current = { id: crypto.randomUUID(), payload }
        }
        const grantId = request.current.id
        setError(null)
        startTransition(async () => {
          try {
            const result = await grantManagedPartner(organizationId, grantId, data)
            setError(result)
            if (result === null) {
              request.current = null
              form.reset()
            }
          } catch {
            setError("Grant confirmation failed. Retry with the same details.")
          }
        })
      }}>
      <fieldset disabled={pending} className="space-y-3">
        <legend className="font-semibold">Grant managed access</legend>
        <label className="block space-y-1">
          <span>Agreement reference</span>
          <input name="agreementRef" required maxLength={100} className={inputClass} />
        </label>
        <p className="text-sm text-muted">Use an internal reference. Keep prices and customer details out of this field.</p>
        <div className="grid gap-3 sm:grid-cols-2">
          <label className="block space-y-1">
            <span>Start (UTC)</span>
            <input type="datetime-local" name="startsAt" required className={inputClass} />
          </label>
          <label className="block space-y-1">
            <span>End (UTC, exclusive)</span>
            <input type="datetime-local" name="endsAt" required className={inputClass} />
          </label>
        </div>
        <button className="rounded-md bg-foreground px-4 py-2 text-sm font-medium text-background disabled:opacity-50">
          {pending ? "Granting…" : "Grant managed access"}
        </button>
      </fieldset>
      {error && <p role="alert" className="text-sm text-red-700">{error}</p>}
    </form>
  )
}

export function ManagedPartnerRevokeButton({ organizationId, grantId }: {
  organizationId: string
  grantId: string
}) {
  const [confirming, setConfirming] = useState(false)
  const [pending, startTransition] = useTransition()
  const [error, setError] = useState<string | null>(null)

  return (
    <div className="mt-2 space-y-2 text-sm">
      {confirming ? (
        <>
          <p>This ends the grant immediately. Any separate Stripe subscription remains in effect.</p>
          <button type="button" disabled={pending} className="mr-4 text-red-700 underline" onClick={() => {
            setError(null)
            startTransition(async () => {
              try {
                const result = await revokeManagedPartner(organizationId, grantId)
                setError(result)
                if (result === null) setConfirming(false)
              } catch {
                setError("Revocation confirmation failed. Check the grant status before retrying.")
              }
            })
          }}>
            {pending ? "Revoking…" : "Confirm revocation"}
          </button>
          <button type="button" disabled={pending} onClick={() => setConfirming(false)} className="underline">Cancel</button>
        </>
      ) : (
        <button type="button" onClick={() => setConfirming(true)} className="text-red-700 underline">Revoke grant</button>
      )}
      {error && <p role="alert" className="text-red-700">{error}</p>}
    </div>
  )
}
