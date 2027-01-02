"use client"

import { useSyncExternalStore, type ComponentProps } from "react"

const subscribe = () => () => {}
const client = () => true
const server = () => false

// These forms depend on client handlers to invoke their Server Actions.
// Keep native controls inert until the handler is attached, with POST as backup.
export function InteractiveForm({
  children,
  className,
  onSubmit,
}: Pick<ComponentProps<"form">, "children" | "className" | "onSubmit">) {
  const ready = useSyncExternalStore(subscribe, client, server)

  return (
    <form method="post" onSubmit={onSubmit}>
      <fieldset disabled={!ready} className={`min-w-0 ${className}`}>
        {!ready && (
          <p role="status" className="text-sm text-muted">
            This form requires JavaScript. Wait for it to load, or enable
            JavaScript and reload the page.
          </p>
        )}
        {children}
      </fieldset>
    </form>
  )
}
