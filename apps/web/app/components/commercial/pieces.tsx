import type { ReactNode } from "react"
import type { LucideIcon } from "lucide-react"

export function Empty({ icon: Icon, title, children }: {
  icon: LucideIcon
  title: string
  children?: ReactNode
}) {
  return <div className="cx-empty">
    <span className="cx-symbol"><Icon size={23} strokeWidth={1.6} /></span>
    <h3>{title}</h3>
    {children}
  </div>
}

export function Status({ value }: { value: string }) {
  return <span className="cx-status" data-status={value}>{value.replaceAll("_", " ")}</span>
}

export function Loading({ name }: { name: string }) {
  return <div className="cx cx-skeleton" role="status">
    <span className="sr-only">Loading {name}…</span>
    <div className="cx-between"><div /><div /></div>
    <div className="cx-grid"><div /><div /><div /></div>
    <div className="cx-card" />
  </div>
}
