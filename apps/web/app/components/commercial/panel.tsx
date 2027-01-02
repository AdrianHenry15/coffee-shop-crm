"use client"

import { useId, useRef, type ReactNode } from "react"
import { X } from "lucide-react"
import { useFormStatus } from "react-dom"

export function Panel({ label, title, children, secondary = false, tourTarget }: {
  label: ReactNode
  title: string
  children: ReactNode
  secondary?: boolean
  tourTarget?: string
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  const heading = useId()
  return <>
    <button type="button" data-tour={tourTarget} className={secondary ? "cx-button secondary" : "cx-button"}
      aria-haspopup="dialog" onClick={() => dialog.current?.showModal()}>{label}</button>
    <dialog ref={dialog} className="cx-sheet" aria-labelledby={heading}
      onClick={event => {
        if (event.target === dialog.current) dialog.current?.close()
      }}>
      <div>
        <header className="cx-between">
          <h2 id={heading}>{title}</h2>
          <button type="button" className="cx-icon" aria-label="Close" onClick={() => dialog.current?.close()}><X size={20} /></button>
        </header>
        {children}
      </div>
    </dialog>
  </>
}

export function Submit({ children, value, name = "operation", disabled = false }: {
  children: ReactNode
  value: string
  name?: string
  disabled?: boolean
}) {
  const { pending } = useFormStatus()
  return <button className="cx-button" name={name} value={value} disabled={pending || disabled}>
    {pending ? "Saving…" : children}
  </button>
}
