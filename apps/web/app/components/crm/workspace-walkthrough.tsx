"use client"

import {
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
  useSyncExternalStore,
} from "react"
import { usePathname, useRouter } from "next/navigation"
import "driver.js/dist/driver.css"

type Props = {
  slug: string
  userId: string
  organizationId: string
  canManageBusiness: boolean
}

type Progress = {
  index: number
  active: boolean
  completed: boolean
}

type WalkthroughStep = {
  page: string
  target: string
  fallbackTarget?: string
  title: string
  description: string
  managerOnly?: boolean
}

const storageEvent = "crm:walkthrough-progress"
const memory = new Map<string, string>()

const allSteps: WalkthroughStep[] = [
  {
    page: "leads",
    target: "lead-name",
    title: "Who is the opportunity for?",
    description:
      "Enter the person or business you want to follow up with. The name is required when saving a lead, but you can continue this walkthrough without entering anything.",
  },
  {
    page: "leads",
    target: "lead-email",
    title: "Add their email",
    description:
      "Enter an email address if you have one. You can leave this blank and update it later.",
  },
  {
    page: "leads",
    target: "lead-phone",
    title: "Add their phone number",
    description:
      "Keep their phone number here so you can reach them when following up. This is optional.",
  },
  {
    page: "leads",
    target: "lead-notes",
    title: "Remember the details",
    description:
      "Keep a note about what they need, what you discussed, or when you plan to follow up.",
  },
  {
    page: "leads",
    target: "lead-form",
    title: "Save when you’re ready",
    description:
      "Select Create lead when you want to save these details. You can continue this walkthrough without submitting anything.",
  },
  {
    page: "leads",
    target: "lead-list",
    title: "Manage your leads here",
    description:
      "Saved leads appear here. Track your follow-up and review potential customers. You can continue even when this list is empty.",
  },
  {
    page: "leads",
    target: "lead-list",
    title: "Turn an opportunity into a customer",
    description:
      "When a lead is ready, use its Convert action to create a linked customer. You can continue without converting anyone.",
  },
  {
    page: "customers",
    target: "customer-form",
    title: "Add customers directly",
    description:
      "Already working with someone? Add them here without creating a lead first. This walkthrough does not submit the form.",
  },
  {
    page: "customers",
    target: "customer-name",
    title: "Identify the customer",
    description:
      "Use the person or business name you want to recognize in estimates and jobs. The name is required when you actually create a customer.",
  },
  {
    page: "customers",
    target: "customer-email",
    title: "Keep their contact email",
    description:
      "Store the address you use to contact this customer. A valid customer email is needed when sending an estimate review link.",
  },
  {
    page: "customers",
    target: "customer-notes",
    title: "Keep useful context",
    description:
      "Add information that helps your team understand the customer. You can add more notes and activity from their customer record later.",
  },
  {
    page: "customers",
    target: "customer-list",
    title: "Your customer directory",
    description:
      "Customers you add or convert appear here. Open a customer record to review their details and activity. You can continue even when the directory is empty.",
  },
  {
    page: "estimates",
    target: "estimate-list",
    title: "Track your quotes",
    description:
      "Saved estimates appear here with their customer, total, and status. Open View details to review an estimate. You can continue even when this list is empty.",
  },
  {
    page: "estimates",
    target: "estimate-customer",
    fallbackTarget: "estimate-create",
    managerOnly: true,
    title: "Choose who you’re quoting",
    description:
      "An estimate belongs to a customer. Select an existing customer here. If you have no customers yet, this section explains how to add one. No customer needs to be created for this walkthrough.",
  },
  {
    page: "estimates",
    target: "estimate-services",
    fallbackTarget: "estimate-create",
    managerOnly: true,
    title: "Describe the work",
    description:
      "Add a description, quantity, and unit price for each service. Add or remove services while preparing the draft. Nothing needs to be entered to continue.",
  },
  {
    page: "estimates",
    target: "estimate-total",
    fallbackTarget: "estimate-create",
    managerOnly: true,
    title: "Review the total",
    description:
      "The estimate total is calculated from the quantities and unit prices. Review it before saving or sending an estimate.",
  },
  {
    page: "estimates",
    target: "estimate-notes",
    fallbackTarget: "estimate-create",
    managerOnly: true,
    title: "Prepare a draft",
    description:
      "Add any estimate notes and use Save draft estimate when you are ready. Draft line items remain editable. You can move on without saving.",
  },
  {
    page: "estimates",
    target: "estimate-list",
    title: "From quote to accepted work",
    description:
      "Owners and admins can send a customer review link from an estimate’s details page. Sending locks its line items. The customer can accept or decline without an account. This walkthrough sends no emails.",
  },
  {
    page: "jobs",
    target: "job-list",
    title: "Track customer work",
    description:
      "Jobs show the work your business has scheduled, started, and completed. Open a job to review its details. This walkthrough works with an empty job list too.",
  },
  {
    page: "jobs",
    target: "job-create",
    managerOnly: true,
    title: "Create work for a customer",
    description:
      "Choose a customer and optionally link an available accepted estimate. Starting from Schedule job on an accepted estimate preselects that customer and estimate.",
  },
  {
    page: "jobs",
    target: "job-title",
    fallbackTarget: "job-create",
    managerOnly: true,
    title: "Give the job a clear name",
    description:
      "Use a title your team will recognize, then describe the work. If no customer exists yet, the creation section shows how to add one first.",
  },
  {
    page: "jobs",
    target: "job-start",
    fallbackTarget: "job-create",
    managerOnly: true,
    title: "Plan the schedule",
    description:
      "Enter the planned start and end in your workspace’s timezone. The end must be after the start. You can also leave the schedule blank and update it later.",
  },
  {
    page: "jobs",
    target: "job-list",
    title: "Follow the work through completion",
    description:
      "Owners and admins manage job details and employee assignments. Members can move scheduled work to In progress and then Completed. Use Schedule to see upcoming work.",
  },
  {
    page: "schedule",
    target: "schedule-overview",
    title: "See upcoming work",
    description:
      "Review jobs with a scheduled start here, along with their customer and assigned employees. Times use your workspace’s timezone. An empty schedule is fine—you can continue without scheduling anything.",
  },
  {
    page: "employees",
    target: "employee-directory",
    managerOnly: true,
    title: "Keep your staff directory",
    description:
      "Owners and admins manage employee records here. Employees can be assigned to jobs without having a login. Creating an employee does not send an invitation or grant workspace access.",
  },
  {
    page: "catalog",
    target: "catalog-list",
    title: "Organize products and services",
    description:
      "Your catalog keeps the products and services your business offers. Open an item to review its details. You can explore this walkthrough with an empty catalog.",
  },
  {
    page: "catalog",
    target: "catalog-templates",
    title: "Start with the right fields",
    description:
      "Templates define the information a catalog item needs, such as dimensions, power source, service area, or duration. You can open Templates later; use Next to continue this walkthrough.",
  },
  {
    page: "catalog",
    target: "catalog-create",
    fallbackTarget: "catalog-list",
    managerOnly: true,
    title: "Add a catalog item",
    description:
      "New item opens the catalog creation page. Prepare the item using the appropriate template. You do not need to create or publish an item during this walkthrough.",
  },
  {
    page: "catalog",
    target: "catalog-connections",
    fallbackTarget: "catalog-list",
    managerOnly: true,
    title: "Connect your website",
    description:
      "Website connections is where you configure access for a website integration. You can return here when your website is ready to use the catalog.",
  },
  {
    page: "settings",
    target: "settings-profile",
    title: "Check your business details",
    description:
      "Review your workspace’s business information and timezone here. The workspace owner can update these settings. Your personal account details are managed separately under Your account.",
  },
  {
    page: "settings",
    target: "settings-lead-capture",
    managerOnly: true,
    title: "Collect website inquiries",
    description:
      "Owners and admins can enable a public contact form and share its link. Submitted inquiries appear in Leads. You can review these controls without enabling the form.",
  },
  {
    page: "settings",
    target: "settings-billing",
    title: "Understand your plan",
    description:
      "Review your current subscription, usage, and available plans here. Only the workspace owner can manage billing. Exploring this walkthrough does not start Checkout or change your plan.",
  },
  {
    page: "settings",
    target: "settings-team",
    title: "Give teammates workspace access",
    description:
      "Team members are people with accounts that can access this workspace. The owner manages invitations, roles, and access here. Employee records are separate and do not grant login access.",
  },
  {
    page: "settings",
    target: "settings-team",
    title: "Explore at your own pace",
    description:
      "You’ve explored the main workspace sections. Continue with your own customers and work whenever you’re ready. Reopen Help & walkthroughs from the sidebar to revisit these hints.",
  },
]

const pageLabels: Record<string, string> = {
  leads: "Leads",
  customers: "Customers",
  estimates: "Estimates",
  jobs: "Jobs",
  schedule: "Schedule",
  employees: "Employees",
  catalog: "Catalog",
  settings: "Settings",
}

function readStored(key: string): string {
  try {
    return localStorage.getItem(key) ?? memory.get(key) ?? ""
  } catch {
    return memory.get(key) ?? ""
  }
}

function writeStored(key: string, progress: Progress) {
  const value = JSON.stringify(progress)
  memory.set(key, value)

  try {
    localStorage.setItem(key, value)
  } catch {
    // Continue for this session when browser storage is unavailable.
  }

  window.dispatchEvent(new Event(storageEvent))
}

function subscribe(callback: () => void) {
  window.addEventListener("storage", callback)
  window.addEventListener(storageEvent, callback)

  return () => {
    window.removeEventListener("storage", callback)
    window.removeEventListener(storageEvent, callback)
  }
}

function serverSnapshot() {
  return ""
}

function parseProgress(value: string, stepCount: number): Progress | null {
  try {
    const parsed: unknown = JSON.parse(value)

    if (
      typeof parsed !== "object" ||
      parsed === null ||
      !("index" in parsed) ||
      !("active" in parsed) ||
      !("completed" in parsed) ||
      typeof parsed.index !== "number" ||
      !Number.isInteger(parsed.index) ||
      parsed.index < 0 ||
      parsed.index >= stepCount ||
      typeof parsed.active !== "boolean" ||
      typeof parsed.completed !== "boolean"
    ) {
      return null
    }

    return {
      index: parsed.index,
      active: parsed.active,
      completed: parsed.completed,
    }
  } catch {
    return null
  }
}

export function WorkspaceWalkthrough({
  slug,
  userId,
  organizationId,
  canManageBusiness,
}: Props) {
  const router = useRouter()
  const pathname = usePathname()
  const dialogRef = useRef<HTMLDialogElement>(null)
  const [confirmRestart, setConfirmRestart] = useState(false)

  const storageKey =
    `crm:workspace-walkthrough:v3:${userId}:${organizationId}:` +
    (canManageBusiness ? "manager" : "member")

  const steps = useMemo(
    () =>
      allSteps.filter(
        (candidate) => !candidate.managerOnly || canManageBusiness,
      ),
    [canManageBusiness],
  )

  const getSnapshot = useCallback(() => readStored(storageKey), [storageKey])

  const snapshot = useSyncExternalStore(subscribe, getSnapshot, serverSnapshot)

  const progress = useMemo(
    () => parseProgress(snapshot, steps.length),
    [snapshot, steps.length],
  )

  const index = progress?.index ?? 0
  const active = progress?.active ?? false
  const step = steps[index]
  const stepPath = `/org/${slug}/${step.page}`
  const stepPageLabel = pageLabels[step.page] ?? step.page

  function start(restart = false) {
    const nextIndex = restart || progress?.completed ? 0 : index
    const nextPath = `/org/${slug}/${steps[nextIndex].page}`

    writeStored(storageKey, {
      index: nextIndex,
      active: true,
      completed: false,
    })

    if (pathname !== nextPath) {
      router.push(nextPath)
    }
  }

  // Keep new users on their dashboard instead of starting a tour.
  useEffect(() => {
    const url = new URL(window.location.href)

    if (url.searchParams.get("tour") !== "welcome") return

    url.searchParams.delete("tour")

    router.replace(`${url.pathname}${url.search}${url.hash}`, {
      scroll: false,
    })
  }, [pathname, router])

  useEffect(() => {
    function openHelp(event: Event) {
      if (!(event instanceof CustomEvent) || event.detail?.slug !== slug) {
        return
      }

      const current = parseProgress(readStored(storageKey), steps.length)

      if (current?.active) {
        writeStored(storageKey, { ...current, active: false })
      }

      setConfirmRestart(false)

      if (!dialogRef.current?.open) {
        dialogRef.current?.showModal()
      }
    }

    window.addEventListener("crm:open-help", openHelp)

    return () => {
      window.removeEventListener("crm:open-help", openHelp)
    }
  }, [slug, storageKey, steps.length])

  useEffect(() => {
    if (!active || pathname !== stepPath) return

    let disposed = false
    let stopHighlight: (() => void) | undefined
    let observer: MutationObserver | undefined
    let timeout: ReturnType<typeof setTimeout> | undefined

    function save(nextIndex: number, nextActive = true) {
      writeStored(storageKey, {
        index: nextIndex,
        active: nextActive,
        completed: false,
      })

      if (nextActive) {
        const nextPath = `/org/${slug}/${steps[nextIndex].page}`

        if (pathname !== nextPath) {
          router.push(nextPath)
        }
      }
    }

    async function mountHighlight() {
      const { driver } = await import("driver.js")

      if (disposed) return

      const tour = driver({
        animate: false,
        overlayOpacity: 0.45,
        stagePadding: 6,
        stageRadius: 8,
        popoverClass: "crm-walkthrough",
        allowClose: true,
        disableActiveInteraction: false,
        onDestroyed: () => {
          if (!disposed) save(index, false)
        },
      })

      stopHighlight = () => tour.destroy()

      function show(element?: HTMLElement) {
        observer?.disconnect()
        if (timeout) clearTimeout(timeout)

        if (disposed) return

        const buttons: ("previous" | "next" | "close")[] = ["close"]

        if (index > 0) buttons.unshift("previous")
        buttons.push("next")

        tour.highlight({
          element,
          popover: {
            title: `${index + 1} of ${steps.length}: ${step.title}`,
            description: element
              ? step.description
              : `${step.description} This control is not visible right now, but you can continue.`,
            showButtons: buttons,
            nextBtnText: index === steps.length - 1 ? "Finish" : "Next",
            doneBtnText: index === steps.length - 1 ? "Finish" : "Next",
            prevBtnText: "Back",
            onPrevClick: () => save(Math.max(0, index - 1)),
            onNextClick: () => {
              if (index === steps.length - 1) {
                writeStored(storageKey, {
                  index,
                  active: false,
                  completed: true,
                })
              } else {
                save(index + 1)
              }
            },
            onCloseClick: () => save(index, false),
          },
        })
      }

      function findTarget() {
        const targets = [step.target, step.fallbackTarget].filter(
          (target): target is string => Boolean(target),
        )

        for (const target of targets) {
          const element =
            document.querySelector<HTMLElement>(`[data-tour="${target}"]`) ??
            document.getElementById(target)

          if (!element) continue

          const rect = element.getBoundingClientRect()

          if (rect.width === 0 || rect.height === 0) continue

          show(element)
          return true
        }

        return false
      }

      if (!findTarget()) {
        observer = new MutationObserver(() => {
          findTarget()
        })

        observer.observe(document.body, {
          childList: true,
          subtree: true,
        })

        timeout = setTimeout(() => show(), 1_500)
      }
    }

    void mountHighlight().catch(() => {
      if (!disposed) save(index, false)
    })

    return () => {
      disposed = true
      observer?.disconnect()
      if (timeout) clearTimeout(timeout)
      stopHighlight?.()
    }
  }, [active, index, pathname, stepPath, step, steps, storageKey, slug, router])

  return (
    <dialog
      ref={dialogRef}
      aria-labelledby="workspace-help-title"
      onClose={() => {
        setConfirmRestart(false)

        const helpButton = document.getElementById("workspace-help-button")
        const mobileMenu = document.querySelector<HTMLElement>(
          "[data-tour-mobile-menu]",
        )

        if (
          helpButton &&
          helpButton.getBoundingClientRect().width > 0 &&
          helpButton.getBoundingClientRect().right > 0
        ) {
          helpButton.focus()
        } else {
          mobileMenu?.focus()
        }
      }}
      className="fixed inset-0 m-auto max-h-[85dvh] w-[calc(100%-2rem)] max-w-lg overflow-y-auto rounded-2xl border border-border bg-surface p-0 text-foreground shadow-2xl backdrop:bg-black/60">
      <div className="flex items-start justify-between gap-4 border-b border-border p-6">
        <div>
          <p className="font-mono text-xs uppercase tracking-widest text-primary">
            CoffeeShopCRM help
          </p>

          <h2
            id="workspace-help-title"
            className="mt-2 font-mono text-xl font-semibold">
            Help & walkthroughs
          </h2>
        </div>

        <button
          type="button"
          onClick={() => dialogRef.current?.close()}
          className="rounded-lg border border-border px-3 py-2 text-sm hover:bg-surface-secondary">
          Close
        </button>
      </div>

      <div className="space-y-6 p-6">
        <p className="text-sm leading-6 text-muted">
          Explore your customer workflow, schedule, catalog, and workspace
          settings with optional hints. Start, pause, or revisit the walkthrough
          whenever you need it.
        </p>

        <section className="rounded-xl border border-border bg-surface-secondary p-5">
          <h3 className="font-mono text-base font-semibold">
            Your customer workflow
          </h3>

          <p className="mt-2 text-sm leading-6 text-muted">
            Learn where to capture inquiries, manage customers, prepare
            estimates, and schedule work.
          </p>

          <p role="status" className="mt-4 text-xs font-medium text-primary">
            {progress?.completed
              ? "Walkthrough completed"
              : index > 0
                ? `Saved at step ${index + 1} of ${steps.length} · ${stepPageLabel}`
                : `${steps.length} optional steps`}
          </p>

          {index > 0 && !progress?.completed && (
            <p className="mt-2 text-xs text-muted">Next hint: {step.title}</p>
          )}

          {confirmRestart ? (
            <div className="mt-5 space-y-4 border-t border-border pt-4">
              <div>
                <p className="text-sm font-semibold">
                  Restart from the beginning?
                </p>

                <p className="mt-1 text-sm text-muted">
                  Only walkthrough progress will reset. Your leads, customers,
                  and other saved records will stay as they are.
                </p>
              </div>

              <div className="flex flex-wrap gap-3">
                <button
                  type="button"
                  onClick={() => {
                    dialogRef.current?.close()
                    start(true)
                  }}
                  className="rounded-lg bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground hover:opacity-90">
                  Restart walkthrough
                </button>

                <button
                  type="button"
                  onClick={() => setConfirmRestart(false)}
                  className="rounded-lg border border-border px-4 py-2 text-sm hover:bg-surface">
                  Keep my progress
                </button>
              </div>
            </div>
          ) : (
            <div className="mt-5 flex flex-wrap items-center gap-4">
              <button
                type="button"
                onClick={() => {
                  if (progress?.completed) {
                    setConfirmRestart(true)
                    return
                  }

                  dialogRef.current?.close()
                  start()
                }}
                className="rounded-lg bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground hover:opacity-90">
                {progress?.completed
                  ? "Restart walkthrough"
                  : index > 0
                    ? "Resume walkthrough"
                    : "Start walkthrough"}
              </button>

              {index > 0 && !progress?.completed && (
                <button
                  type="button"
                  onClick={() => setConfirmRestart(true)}
                  className="text-sm font-medium text-muted hover:text-foreground hover:underline">
                  Restart
                </button>
              )}
            </div>
          )}
        </section>

        <div className="border-t border-border pt-5">
          <p className="text-sm font-medium">Need a hand?</p>

          <a
            href="mailto:ahenry@thirdgenerationstudios.com"
            className="mt-2 inline-block text-sm text-primary hover:underline">
            Contact Third Generation Studios
          </a>

          <p className="mt-3 text-xs leading-5 text-muted">
            Walkthrough progress is saved for this account and workspace in this
            browser.
          </p>
        </div>
      </div>
    </dialog>
  )
}

export function WorkspaceWalkthroughWelcome({
  slug,
  userId,
  organizationId,
  canManageBusiness,
}: Props) {
  const pathname = usePathname()
  const storageKey =
    `crm:workspace-walkthrough:v3:${userId}:${organizationId}:` +
    (canManageBusiness ? "manager" : "member")

  const getSnapshot = useCallback(() => readStored(storageKey), [storageKey])

  const snapshot = useSyncExternalStore(subscribe, getSnapshot, serverSnapshot)

  if (pathname !== `/org/${slug}/dashboard` || snapshot) {
    return null
  }

  return (
    <section
      aria-labelledby="workspace-welcome-title"
      className="mb-8 rounded-xl border border-primary/25 bg-surface p-5 md:p-6">
      <div className="flex flex-wrap items-start justify-between gap-5">
        <div className="max-w-xl">
          <p className="font-mono text-xs uppercase tracking-widest text-primary">
            Get started
          </p>

          <h2
            id="workspace-welcome-title"
            className="mt-2 font-mono text-lg font-semibold text-foreground">
            Get comfortable with your workspace
          </h2>

          <p className="mt-2 text-sm leading-6 text-muted">
            Follow your customer workflow, find scheduled work, and learn where
            to manage your catalog and workspace.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-4">
          <button
            type="button"
            onClick={() =>
              window.dispatchEvent(
                new CustomEvent("crm:open-help", {
                  detail: { slug },
                }),
              )
            }
            className="rounded-lg bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground hover:opacity-90">
            Explore the app
          </button>

          <button
            type="button"
            onClick={() =>
              writeStored(storageKey, {
                index: 0,
                active: false,
                completed: false,
              })
            }
            className="text-sm text-muted hover:text-foreground hover:underline">
            Maybe later
          </button>
        </div>
      </div>
    </section>
  )
}
