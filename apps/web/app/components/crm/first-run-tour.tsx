"use client"

import { usePathname } from "next/navigation"
import { useSyncExternalStore } from "react"

const eventName = "crm:welcome-dismissed"
const dismissed = new Set<string>()

function subscribe(update: () => void) {
  window.addEventListener(eventName, update)
  return () => window.removeEventListener(eventName, update)
}

function openHelp(slug?: string) {
  window.dispatchEvent(new CustomEvent("crm:open-help", { detail: { slug } }))
}

export function HelpLauncher() {
  return <button id="workspace-help-button" type="button" aria-haspopup="dialog"
    className="cx-button secondary" onClick={() => openHelp()}>Help &amp; walkthroughs</button>
}

export function FirstRunTour({ slug, userId, organizationId }: {
  slug: string
  userId: string
  organizationId: string
}) {
  const pathname = usePathname()
  const key = `crm:help-welcome:${userId}:${organizationId}`
  const hidden = useSyncExternalStore(subscribe, () => {
    try {
      return dismissed.has(key) || !!localStorage.getItem(key) ||
        ["manager", "member"].some(role =>
          !!localStorage.getItem(`crm:workspace-walkthrough:v3:${userId}:${organizationId}:${role}`),
        )
    } catch {
      return dismissed.has(key)
    }
  }, () => true)

  function dismiss() {
    dismissed.add(key)
    try {
      localStorage.setItem(key, "1")
    } catch {
      // Keep the welcome dismissed for the session.
    }
    window.dispatchEvent(new Event(eventName))
  }

  if (hidden || pathname !== `/org/${slug}/dashboard`) return null

  return <section aria-labelledby="workspace-welcome-title"
    className="mb-8 rounded-xl border border-primary/25 bg-surface p-5">
    <h2 id="workspace-welcome-title" className="text-lg font-semibold">Get to know your workspace</h2>
    <p className="mt-2 text-sm text-muted">Choose a module to explore with a walkthrough or read at your own pace.</p>
    <div className="mt-4 flex flex-wrap items-center gap-4">
      <button type="button" aria-haspopup="dialog" onClick={() => { dismiss(); openHelp(slug) }}
        className="rounded-lg bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground">Explore help</button>
      <button type="button" onClick={dismiss} className="text-sm text-muted hover:underline">Maybe later</button>
    </div>
  </section>
}
