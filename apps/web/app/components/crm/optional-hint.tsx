"use client"

import { createContext, useContext, useSyncExternalStore, type ReactNode } from "react"

const HintAccount = createContext("")
const preferenceEvent = "crm:hint-preference"
const sessionPreferences = new Map<string, boolean>()

function subscribe(update: () => void) {
  window.addEventListener("storage", update)
  window.addEventListener(preferenceEvent, update)
  return () => {
    window.removeEventListener("storage", update)
    window.removeEventListener(preferenceEvent, update)
  }
}

export function HintPreferences({ userId, children }: { userId: string; children: ReactNode }) {
  return <HintAccount.Provider value={userId}>{children}</HintAccount.Provider>
}

function useHints() {
  const key = `crm:optional-hints:${useContext(HintAccount)}`
  const visible = useSyncExternalStore(subscribe, () => {
    try {
      return localStorage.getItem(key) !== "hide"
    } catch {
      return sessionPreferences.get(key) ?? true
    }
  }, () => true)

  function setVisible(value: boolean) {
    sessionPreferences.set(key, value)
    try {
      localStorage.setItem(key, value ? "show" : "hide")
    } catch {
      // Use the session preference when browser storage is unavailable.
    }
    window.dispatchEvent(new Event(preferenceEvent))
  }

  return { visible, setVisible }
}

export function HintPreferenceControl() {
  const { visible, setVisible } = useHints()
  return <label className="flex items-center gap-2 text-sm">
    <input type="checkbox" checked={visible} onChange={event => setVisible(event.target.checked)} />
    Show optional hints
  </label>
}

export function OptionalHint({ label, children }: { label: string; children: ReactNode }) {
  const { visible } = useHints()
  if (!visible) return null

  return <details className="text-sm leading-6 text-muted">
    <summary className="w-fit cursor-pointer font-medium text-primary">{label}</summary>
    <p className="mt-1">{children}</p>
  </details>
}
