"use client"

import { useEffect, useRef, useState } from "react"
import Link from "next/link"
import { usePathname } from "next/navigation"
import { WorkspaceSwitcher } from "./workspace-switcher"
import { logout } from "@/app/auth/actions"
import { ThemeSwitcher } from "./theme-switcher"
import {
  ShoppingBag, CreditCard, Coffee, PanelLeft, Menu, X, LogOut,
  LayoutDashboard,
  Funnel,
  UserRound,
  ClipboardList,
  BriefcaseBusiness,
  Package,
  CalendarDays,
  UsersRound,
  Settings,
  CircleUserRound,
  CircleHelp,
  MessageSquare,
  ShieldCheck,
} from "lucide-react"

type Organization = {
  id: string
  name: string
  slug: string
}

type Props = {
  currentSlug: string
  organizations: Organization[]
  canManageBilling?: boolean
  canManageEmployees?: boolean
  canAccessPlatformAdmin?: boolean
}

const navigation = [
  { label: "Dashboard", path: "dashboard", icon: LayoutDashboard },
  { label: "Leads", path: "leads", icon: Funnel },
  { label: "Customers", path: "customers", icon: UserRound },
  { label: "Estimates", path: "estimates", icon: ClipboardList },
  { label: "Jobs", path: "jobs", icon: BriefcaseBusiness },
  { label: "Catalog", path: "catalog", icon: Package },
  { label: "Commerce", path: "commerce", icon: ShoppingBag },
  { label: "Rewards", path: "rewards", icon: ShoppingBag },
  { label: "Financials", path: "financials", icon: CreditCard },
  { label: "Schedule", path: "schedule", icon: CalendarDays },
  { label: "Employees", path: "employees", icon: UsersRound },
  { label: "Billing", path: "billing", icon: CreditCard },
  { label: "Settings", path: "settings", icon: Settings },
  { label: "Feedback", path: "feedback", icon: MessageSquare },
  {
    label: "Administration",
    path: "/admin",
    icon: ShieldCheck,
    platformOnly: true,
  },
]

export function Sidebar({
  currentSlug,
  organizations,
  canManageBilling,
  canManageEmployees,
  canAccessPlatformAdmin,
}: Props) {
  const pathname = usePathname()
  const [open, setOpen] = useState(false)

  const [collapsed, collapse] = useState(false)
  const panel = useRef<HTMLElement>(null)

  useEffect(() => {
    const sidebar = panel.current
    if (!open || !sidebar) return
    const media = window.matchMedia("(min-width: 768px)")
    const close = () => setOpen(false)
    if (media.matches) return close()
    const previous = document.activeElement
    const siblings = Array.from(sidebar.parentElement!.children).filter(
      element => element instanceof HTMLElement && element !== sidebar && !element.inert
    ) as HTMLElement[]
    siblings.forEach(element => element.inert = true)
    const overflow = document.body.style.overflow
    document.body.style.overflow = "hidden"
    sidebar.focus()
    media.addEventListener("change", close)
    return () => {
      media.removeEventListener("change", close)
      siblings.forEach(element => element.inert = false)
      document.body.style.overflow = overflow
      if (previous instanceof HTMLElement) previous.focus()
    }
  }, [open])

  return (
    <>
      {/* Mobile header */}
      <header className="flex items-center justify-between border-b border-border bg-surface p-4 md:hidden">
        <Link href="/dashboard" className="font-semibold">
          Coffeeshop
        </Link>

        <button
          data-tour-mobile-menu
          type="button"
          aria-label={open ? "Close menu" : "Open menu"}
          aria-expanded={open}
          aria-controls="crm-sidebar"
          onClick={() => setOpen(!open)}
          className="rounded-md border border-border px-3 py-2">
          <Menu size={20} />
        </button>
      </header>

      {/* Mobile backdrop */}
      {open && (
        <div
          aria-hidden="true"
          onClick={() => setOpen(false)}
          className="fixed inset-0 z-40 bg-black/40 md:hidden"
        />
      )}

      {/* Sidebar */}
      <aside
        id="crm-sidebar"
        ref={panel}
        tabIndex={-1}
        role={open ? "dialog" : undefined}
        aria-modal={open || undefined}
        aria-label="Workspace navigation"
        onKeyDown={event => {
          if (!open) return
          if (event.key === "Escape") setOpen(false)
          if (event.key !== "Tab") return
          const nodes = event.currentTarget.querySelectorAll<HTMLElement>("a[href],button,select")
          const first = nodes[0]
          const last = nodes[nodes.length - 1]
          if (event.shiftKey ? document.activeElement === first || document.activeElement === panel.current : document.activeElement === last) {
            event.preventDefault()
            ;(event.shiftKey ? last : first).focus()
          }
        }}
        className={`
  fixed inset-y-0 left-0 z-50 flex shrink-0 workspace-nav
  flex-col overflow-y-auto border-r border-white/10
  bg-sidebar p-5 text-sidebar-foreground
  transition-[width,transform,visibility] duration-200
  ${collapsed ? "compact" : ""}
  md:visible md:sticky md:top-0 md:h-screen md:translate-x-0
  ${open ? "translate-x-0" : "invisible -translate-x-full"}
`}>
        <Link
          href="/dashboard"
          className="text-lg font-bold"
          onClick={() => setOpen(false)}>
          <Coffee size={24} /><span>Coffeeshop</span>
        </Link>
        <button className="absolute right-4 top-5 md:hidden" aria-label="Close menu" onClick={() => setOpen(false)}><X /></button>
        <button className="hidden md:flex" aria-label={collapsed ? "Expand sidebar" : "Collapse sidebar"} onClick={() => collapse(!collapsed)}><PanelLeft size={20} /></button>

        <div className="mt-6 workspace-picker">
          <WorkspaceSwitcher
            currentSlug={currentSlug}
            organizations={organizations}
          />
        </div>

        <nav className="mt-8 flex-1 space-y-1">
          {navigation
            .filter((item) =>
              item.platformOnly
                ? canAccessPlatformAdmin
                : item.path === "billing" ? canManageBilling : !["employees","commerce","rewards","financials"].includes(item.path) || canManageEmployees,
            )
            .map((item) => {
              const Icon = item.icon
              const href = item.platformOnly
                ? item.path
                : `/org/${currentSlug}/${item.path}`
              const active =
                pathname === href || pathname.startsWith(`${href}/`)

              const group = {dashboard:"Workspace",catalog:"Products & Commerce",schedule:"Operations",billing:"Management",settings: canManageBilling ? "" : "Management"}[item.path]
              return (
                <div key={item.path}>
                {group && <p className="nav-group">{group}</p>}
                <Link
                  title={item.label}
                  href={href}
                  prefetch={item.platformOnly ? false : undefined}
                  onClick={() => setOpen(false)}
                  aria-current={active ? "page" : undefined}
                  className={`flex items-center gap-3 rounded-md px-3 py-2 text-sm transition-colors ${
                    active
                      ? "bg-[#a9e7c7] font-semibold text-[#10382b]"
                      : "text-sidebar-muted hover:bg-white/10 hover:text-white"
                  }`}>
                  <Icon
                    aria-hidden="true"
                    className="h-4.5 w-4.5 shrink-0"
                    strokeWidth={1.7}
                  />
                  <span>{item.label}</span>
                </Link>
                </div>
              )
            })}
        </nav>

        <button
          id="workspace-help-button"
          type="button"
          aria-haspopup="dialog"
          onClick={() => {
            setOpen(false)
            window.dispatchEvent(
              new CustomEvent("crm:open-help", {
                detail: { slug: currentSlug },
              }),
            )
          }}
          className="mb-2 flex w-full items-center gap-3 rounded-md px-3 py-2 text-left text-sm text-sidebar-muted transition-colors hover:bg-white/10 hover:text-white">
          <CircleHelp
            aria-hidden="true"
            className="h-4.5 w-4.5 shrink-0"
            strokeWidth={1.7}
          />
          <span>Help & walkthroughs</span>
        </button>
        <Link
          href="/account"
          onClick={() => setOpen(false)}
          className="mb-4 flex items-center gap-3 rounded-md px-3 py-2 text-sm text-sidebar-muted transition-colors hover:bg-white/10 hover:text-white">
          <CircleUserRound
            aria-hidden="true"
            className="h-4.5 w-4.5 shrink-0"
            strokeWidth={1.7}
          />
          <span>Your Account</span>
        </Link>

        <div className="appearance mb-5 border-t border-white/10 pt-5">
          <ThemeSwitcher />
        </div>

        <Link href="/perks" className="px-3 py-2 text-sm">My perks</Link>
        <form action={logout}>
          <button
            type="submit"
            className="
  w-full rounded-md border border-white/20
  px-3 py-2 text-left text-sm
  text-sidebar-foreground
  transition-colors hover:bg-white/10
">
            <LogOut size={18} /><span>Log out</span>
          </button>
        </form>
      </aside>
    </>
  )
}
