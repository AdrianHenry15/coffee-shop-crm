"use client"

import { useState } from "react"
import { useRouter } from "next/navigation"
import { recoverCheckout } from "./recover-checkout"

export function RecoverCheckoutButton({ slug }: { slug: string }) {
  const router = useRouter()
  const [pending, setPending] = useState(false)
  const [message, setMessage] = useState("")
  const [failed, setFailed] = useState(false)

  async function handleRecover() {
    setPending(true)
    setMessage("")
    setFailed(false)

    try {
      const result = await recoverCheckout(slug)

      setFailed(!result.success)
      setMessage(result.message)
      router.refresh()
    } catch {
      setFailed(true)
      setMessage("Unable to check billing. Reload the page and try again.")
    } finally {
      setPending(false)
    }
  }

  return (
    <div className="space-y-2">
      <button
        type="button"
        onClick={handleRecover}
        disabled={pending}
        className="rounded-md bg-primary px-4 py-2 text-sm font-medium text-primary-foreground disabled:opacity-60">
        {pending ? "Checking Checkout…" : "Check previous Checkout"}
      </button>

      {message && (
        <p role={failed ? "alert" : "status"} className="text-sm">
          {message}
        </p>
      )}
    </div>
  )
}
