"use client"

import { useState } from "react"
import {
  ArrowRight,
  CalendarDays,
  Check,
  ClipboardList,
  Coffee,
  Funnel,
  LayoutDashboard,
  UsersRound,
} from "lucide-react"

const views = [
  {
    id: "leads",
    label: "Capture inquiries",
    icon: Funnel,
    heading: "Your next customer starts here.",
    description: "Keep the request, contact details, and next step together.",
    section: "Leads",
    rows: [
      {
        name: "Taylor Morgan",
        detail: "Exterior cleaning inquiry",
        status: "New",
      },
      {
        name: "Jordan Ellis",
        detail: "Monthly property maintenance",
        status: "Contacted",
      },
      {
        name: "Alex Rivera",
        detail: "Driveway and patio cleaning",
        status: "Qualified",
      },
    ],
  },
  {
    id: "estimates",
    label: "Send an estimate",
    icon: ClipboardList,
    heading: "Make the next step clear.",
    description:
      "Prepare the scope and pricing, then share a customer review link.",
    section: "Estimates",
    rows: [
      {
        name: "Exterior cleaning",
        detail: "Taylor Morgan · $450.00",
        status: "Accepted",
      },
      {
        name: "Property maintenance",
        detail: "Jordan Ellis · $280.00",
        status: "Sent",
      },
      {
        name: "Driveway and patio",
        detail: "Alex Rivera · $325.00",
        status: "Draft",
      },
    ],
  },
  {
    id: "jobs",
    label: "Plan the work",
    icon: UsersRound,
    heading: "Turn accepted work into a plan.",
    description: "Connect the customer, assign employees, and track the job.",
    section: "Jobs",
    rows: [
      {
        name: "Exterior cleaning",
        detail: "Taylor Morgan · Two employees assigned",
        status: "Scheduled",
      },
      {
        name: "Garden maintenance",
        detail: "Casey Parker · One employee assigned",
        status: "In progress",
      },
      {
        name: "Window cleaning",
        detail: "Sam Bennett · Work finished",
        status: "Completed",
      },
    ],
  },
  {
    id: "schedule",
    label: "See what’s next",
    icon: CalendarDays,
    heading: "Give the day some breathing room.",
    description: "See scheduled work in your workspace’s timezone.",
    section: "Schedule",
    rows: [
      {
        name: "Exterior cleaning",
        detail: "Monday · 9:00 AM–11:00 AM",
        status: "Scheduled",
      },
      {
        name: "Garden maintenance",
        detail: "Tuesday · 10:00 AM–12:00 PM",
        status: "Scheduled",
      },
      {
        name: "Property maintenance",
        detail: "Wednesday · 8:30 AM–10:30 AM",
        status: "Scheduled",
      },
    ],
  },
] as const

const stats = [
  { label: "New leads", value: "04", icon: Funnel },
  { label: "Open estimates", value: "03", icon: ClipboardList },
  { label: "Scheduled jobs", value: "06", icon: CalendarDays },
]

export function MarketingProductPreview() {
  const [selected, setSelected] = useState(0)
  const view = views[selected]

  return (
    <div className="relative mx-auto w-full max-w-6xl">
      <div
        aria-hidden="true"
        className="pointer-events-none absolute -inset-4 rounded-[3rem] bg-primary/10 blur-3xl sm:-inset-8"
      />

      <div className="relative overflow-hidden rounded-2xl border border-border bg-surface text-left shadow-2xl shadow-black/10 sm:rounded-3xl">
        <div className="flex items-center justify-between gap-3 border-b border-border bg-surface-secondary px-4 py-3 sm:px-6">
          <div className="flex items-center gap-2">
            <div
              aria-hidden="true"
              className="mr-2 hidden items-center gap-1.5 sm:flex">
              <span className="h-2 w-2 rounded-full bg-muted/30" />
              <span className="h-2 w-2 rounded-full bg-muted/30" />
              <span className="h-2 w-2 rounded-full bg-muted/30" />
            </div>

            <Coffee aria-hidden="true" className="h-4 w-4 text-primary" />

            <span className="font-mono text-xs font-semibold">
              CoffeeShop workspace
            </span>
          </div>

          <span className="rounded-full border border-border bg-surface px-2.5 py-1 text-[10px] font-medium text-muted">
            Interactive preview · Sample data
          </span>
        </div>

        <div className="grid md:grid-cols-[190px_minmax(0,1fr)]">
          <aside
            aria-label="Preview sections"
            className="hidden flex-col bg-[#12372a] p-5 text-white md:flex">
            <div className="flex items-center gap-2.5 border-b border-white/15 pb-5">
              <div className="flex h-9 w-9 items-center justify-center rounded-xl bg-white/10">
                <Coffee aria-hidden="true" className="h-5 w-5" />
              </div>

              <div>
                <p className="font-mono text-sm font-semibold">CoffeeShop</p>
                <p className="mt-0.5 text-[10px] text-white/60">
                  Sample workspace
                </p>
              </div>
            </div>

            <div className="mt-5 flex items-center gap-3 px-3 py-2.5 text-xs text-white/65">
              <LayoutDashboard aria-hidden="true" className="h-4 w-4" />
              Dashboard
            </div>

            <div className="mt-1 space-y-1">
              {views.map((item, index) => {
                const Icon = item.icon

                return (
                  <button
                    key={item.id}
                    type="button"
                    aria-pressed={selected === index}
                    onClick={() => setSelected(index)}
                    className={`flex w-full items-center gap-3 rounded-lg px-3 py-2.5 text-left text-xs transition-colors ${
                      selected === index
                        ? "bg-white/15 font-semibold text-white"
                        : "text-white/65 hover:bg-white/10 hover:text-white"
                    }`}>
                    <Icon aria-hidden="true" className="h-4 w-4" />
                    {item.section}
                  </button>
                )
              })}
            </div>

            <div className="mt-auto pt-12">
              <p className="border-t border-white/15 pt-4 text-[11px] leading-5 text-white/60">
                Your customers.
                <br />
                Your team. Your next move.
              </p>
            </div>
          </aside>

          <div className="min-w-0 space-y-5 bg-background p-4 sm:space-y-6 sm:p-7">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div>
                <p className="font-mono text-[10px] font-semibold uppercase tracking-[0.18em] text-primary">
                  A clearer view of your business
                </p>

                <h3 className="mt-2 text-xl font-semibold tracking-tight sm:text-2xl">
                  {view.heading}
                </h3>
              </div>

              <span className="rounded-full border border-border bg-surface px-3 py-1.5 text-[11px] text-muted">
                Sample workspace
              </span>
            </div>

            <div className="grid grid-cols-3 gap-2 sm:gap-4">
              {stats.map((stat) => {
                const Icon = stat.icon

                return (
                  <div
                    key={stat.label}
                    className="rounded-xl border border-border bg-surface p-3 sm:p-4">
                    <Icon
                      aria-hidden="true"
                      className="mb-3 h-4 w-4 text-primary"
                    />

                    <p className="text-[10px] text-muted sm:text-xs">
                      {stat.label}
                    </p>

                    <p className="mt-1.5 font-mono text-2xl font-semibold sm:text-3xl">
                      {stat.value}
                    </p>
                  </div>
                )
              })}
            </div>

            <div className="overflow-hidden rounded-xl border border-border bg-surface">
              <div className="flex items-center justify-between gap-3 border-b border-border px-4 py-4 sm:px-5">
                <p className="font-mono text-sm font-semibold">
                  {view.section}
                </p>

                <span className="text-[11px] text-muted">Example records</span>
              </div>

              <div className="divide-y divide-border">
                {view.rows.map((row) => (
                  <div
                    key={row.name}
                    className="flex flex-wrap items-center justify-between gap-3 px-4 py-4 sm:px-5">
                    <div className="min-w-0">
                      <p className="text-sm font-medium">{row.name}</p>
                      <p className="mt-1 text-xs leading-5 text-muted">
                        {row.detail}
                      </p>
                    </div>

                    <span className="rounded-full bg-primary/10 px-2.5 py-1 text-[10px] font-semibold text-primary">
                      {row.status}
                    </span>
                  </div>
                ))}
              </div>
            </div>

            <div className="flex items-start gap-3 rounded-xl border border-primary/20 bg-primary/5 p-4">
              <div className="mt-0.5 rounded-full bg-primary/10 p-1.5">
                <Check
                  aria-hidden="true"
                  className="h-3.5 w-3.5 text-primary"
                />
              </div>

              <p className="text-xs leading-6 text-muted">{view.description}</p>
            </div>
          </div>
        </div>

        <div className="border-t border-border bg-surface px-4 py-4 sm:px-6">
          <p className="mb-3 text-center text-[11px] text-muted">
            Explore the workflow. Select a step below.
          </p>

          <div
            aria-label="Explore the product preview"
            className="grid grid-cols-2 gap-2 sm:grid-cols-4">
            {views.map((item, index) => (
              <button
                key={item.id}
                type="button"
                aria-pressed={selected === index}
                onClick={() => setSelected(index)}
                className={`flex items-center justify-center gap-2 rounded-lg px-3 py-3 text-xs font-medium transition-colors ${
                  selected === index
                    ? "bg-primary text-primary-foreground"
                    : "bg-surface-secondary text-muted hover:text-foreground"
                }`}>
                <span className="font-mono opacity-70">
                  {String(index + 1).padStart(2, "0")}
                </span>

                {item.label}

                <ArrowRight
                  aria-hidden="true"
                  className="hidden h-3 w-3 lg:block"
                />
              </button>
            ))}
          </div>
        </div>
      </div>
    </div>
  )
}
