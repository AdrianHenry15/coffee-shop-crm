"use client"

import { useEffect, useId, useRef, useState } from "react"
import Link from "next/link"
import { usePathname, useRouter } from "next/navigation"
import { HintPreferenceControl } from "./optional-hint"
import { consumerModules, workspaceModules, type WalkthroughStep } from "./walkthrough-content"
import "driver.js/dist/driver.css"

type Props = { userId: string } & (
  | { slug: string; organizationId: string; canManageBusiness: boolean; canManageBilling: boolean }
  | { view: string }
)

type Progress = { stepId: string; status: "paused" | "completed" | "skipped" }
type ActiveStep = { moduleId: string; stepId: string }

const memory = new Map<string, string>()
const button = "rounded-lg border border-border px-3 py-2 text-sm hover:bg-surface-secondary"
const primary = "rounded-lg bg-primary px-3 py-2 text-sm font-semibold text-primary-foreground hover:opacity-90"

function readProgress(key: string): Record<string, Progress> {
  try {
    const value = memory.get(key) ?? localStorage.getItem(key)
    const parsed: unknown = value ? JSON.parse(value) : null
    if (!parsed || typeof parsed !== "object") return {}
    return Object.fromEntries(Object.entries(parsed).filter(([, entry]) =>
      entry && typeof entry.stepId === "string" && ["paused", "completed", "skipped"].includes(entry.status),
    ))
  } catch {
    return {}
  }
}

export function WorkspaceWalkthrough(props: Props) {
  const router = useRouter()
  const pathname = usePathname()
  const slug = "slug" in props ? props.slug : undefined
  const view = "view" in props ? props.view : undefined
  const isManager = "slug" in props && props.canManageBusiness
  const isOwner = "slug" in props && props.canManageBilling
  const scope = "slug" in props ? props.organizationId : "consumer"
  // Version the schema and use stable step IDs instead of legacy array indexes.
  const key = `crm:module-walkthrough:v1:${props.userId}:${scope}`
  const dialog = useRef<HTMLDialogElement>(null)
  const titleId = useId()
  const [query, setQuery] = useState("")
  const [progress, setProgress] = useState<Record<string, Progress>>({})
  const [active, setActive] = useState<ActiveStep | null>(null)

  const allowed = (access?: "manager" | "owner") =>
    !access || (access === "manager" ? isManager : isOwner)
  const modules = (slug ? workspaceModules : consumerModules)
    .filter(module => allowed(module.access))
    .map(module => ({ ...module, steps: module.steps.filter(step => allowed(step.access)) }))
  const current = modules.find(module => module.id === active?.moduleId)
  const index = current?.steps.findIndex(step => step.id === active?.stepId) ?? -1
  const step = current?.steps[index]
  const previous = current?.steps[index - 1]
  const next = current?.steps[index + 1]
  const stepCount = current?.steps.length
  const moduleId = current?.id
  const stepPath = step && (slug ? `/org/${slug}/${step.page}` : "/perks")
  const onStepPage = pathname === stepPath && (!!slug || view === step?.page)

  function start(moduleId: string, step: WalkthroughStep) {
    dialog.current?.close()
    setActive({ moduleId, stepId: step.id })
    if (slug ? pathname !== `/org/${slug}/${step.page}` : view !== step.page) {
      router.push(stepHref(step, slug))
    }
  }

  function restoreFocus() {
    const opener = document.getElementById("workspace-help-button")
    const rect = opener?.getBoundingClientRect()
    if (rect && rect.width > 0 && rect.right > 0) opener?.focus({ preventScroll: true })
    else document.querySelector<HTMLElement>("[data-tour-mobile-menu]")?.focus()
  }

  useEffect(() => {
    function openHelp(event: Event) {
      if (!(event instanceof CustomEvent) || event.detail?.slug !== slug) return
      setActive(null)
      setProgress(readProgress(key))
      dialog.current?.showModal()
    }

    window.addEventListener("crm:open-help", openHelp)
    return () => window.removeEventListener("crm:open-help", openHelp)
  }, [key, slug])

  useEffect(() => {
    if (!slug || pathname !== `/org/${slug}/dashboard`) return
    const url = new URL(window.location.href)
    if (url.searchParams.get("tour") !== "welcome") return
    url.searchParams.delete("tour")
    router.replace(`${url.pathname}${url.search}${url.hash}`, { scroll: false })
  }, [pathname, router, slug])

  useEffect(() => {
    if (!step || !moduleId || !stepPath) return

    saveProgress(key, moduleId, { stepId: step.id, status: "paused" })
  }, [key, moduleId, step, stepPath])

  useEffect(() => {
    if (!step || !moduleId || !stepPath) return
    if (!onStepPage) {
      const timeout = window.setTimeout(() => {
        setActive(null)
        restoreFocus()
      }, 10_000)
      return () => window.clearTimeout(timeout)
    }

    let disposed = false
    let destroy: (() => void) | undefined
    let observer: MutationObserver | undefined
    let timeout: number | undefined

    function stop() {
      setActive(null)
      requestAnimationFrame(restoreFocus)
    }

    async function highlight(currentStep: WalkthroughStep, currentModule: string) {
      const { driver } = await import("driver.js")
      if (disposed) return

      const tour = driver({
        animate: false,
        smoothScroll: false,
        disableActiveInteraction: true,
        focus: "popover",
        overlayOpacity: 0.45,
        stagePadding: 6,
        stageRadius: 8,
        popoverClass: "crm-walkthrough",
        onDestroyed: () => {
          if (!disposed) stop()
        },
      })
      destroy = () => tour.destroy()

      function advance(destination: WalkthroughStep) {
        setActive({ moduleId: currentModule, stepId: destination.id })
        if (currentStep.page !== destination.page) router.push(stepHref(destination, slug))
      }

      function show(element?: HTMLElement) {
        observer?.disconnect()
        window.clearTimeout(timeout)

        tour.highlight({
          element,
          popover: {
            title: `${index + 1} of ${stepCount} · ${currentStep.title}`,
            description: element
              ? currentStep.description
              : `${currentStep.description} The control is currently unavailable on this screen.`,
            showButtons: previous ? ["previous", "next", "close"] : ["next", "close"],
            prevBtnText: "Back",
            nextBtnText: next ? "Next" : "Finish",
            onPrevClick: () => {
              if (previous) advance(previous)
            },
            onNextClick: () => {
              if (next) advance(next)
              else {
                saveProgress(key, currentModule, { stepId: currentStep.id, status: "completed" })
                stop()
              }
            },
            onCloseClick: stop,
            onPopoverRender: ({ closeButton, footerButtons }) => {
              closeButton.setAttribute("aria-label", "Pause walkthrough")
              closeButton.title = "Pause walkthrough"
              const pause = document.createElement("button")
              pause.type = "button"
              pause.textContent = "Pause"
              pause.addEventListener("click", stop)
              footerButtons.prepend(pause)
            },
          },
        })
      }

      function visibleTarget(id?: string) {
        if (!id) return undefined
        return Array.from(document.querySelectorAll<HTMLElement>(`[data-tour="${id}"]`)).find(element =>
          element.getClientRects().length > 0 &&
          !element.closest("[inert], [aria-hidden='true'], dialog") &&
          getComputedStyle(element).visibility === "visible",
        )
      }

      function findTarget() {
        const target = visibleTarget(currentStep.target)
        if (target) show(target)
        return !!target
      }

      if (!findTarget()) {
        observer = new MutationObserver(findTarget)
        observer.observe(document.body, { childList: true, subtree: true, attributes: true })
        timeout = window.setTimeout(() => show(visibleTarget(currentStep.fallback)), 900)
      }
    }

    void highlight(step, moduleId).catch(() => {
      if (!disposed) stop()
    })

    return () => {
      disposed = true
      observer?.disconnect()
      window.clearTimeout(timeout)
      destroy?.()
    }
  }, [index, key, moduleId, next, onStepPage, previous, router, slug, step, stepCount, stepPath])

  const search = query.toLowerCase().trim().split(/\s+/)
  const consumerMatch = !!slug && search.every(term =>
    "consumer accounts and my perks profile wallet offers receipts claim purchases rewards".includes(term),
  )
  const results = modules.filter(module => {
    const text = [module.title, ...module.steps.flatMap(step => [step.title, step.description])].join(" ").toLowerCase()
    return search.every(term => text.includes(term))
  })

  return (
    <dialog ref={dialog} aria-labelledby={titleId} onClose={restoreFocus}
      className="fixed inset-0 m-auto max-h-[85dvh] w-[calc(100%-2rem)] max-w-2xl overflow-y-auto rounded-2xl border border-border bg-surface p-0 text-foreground shadow-2xl backdrop:bg-black/60">
      <header className="flex items-center justify-between gap-4 border-b border-border p-5">
        <h2 id={titleId} className="text-xl font-semibold">Help & walkthroughs</h2>
        <button type="button" onClick={() => dialog.current?.close()} className={button}>Close</button>
      </header>
      <div className="space-y-4 p-5">
        <label className="block text-sm font-medium">
          Search help
          <input type="search" value={query} onChange={event => setQuery(event.target.value)}
            className="mt-1 block w-full rounded-lg border border-border bg-background px-3 py-2" />
        </label>
        <HintPreferenceControl />
        <div aria-live="polite" className="sr-only">{results.length + Number(consumerMatch)} help topics found</div>
        {!results.length && !consumerMatch && <p className="text-sm text-muted">No matching topics.</p>}
        {results.map(module => {
          const saved = progress[module.id]
          const savedIndex = module.steps.findIndex(step => step.id === saved?.stepId)
          const canResume = saved?.status === "paused" && savedIndex >= 0
          const first = module.steps[0]
          return (
            <section key={module.id} className="space-y-3 rounded-xl border border-border bg-surface-secondary p-4">
              <h3 className="font-semibold">{module.title}</h3>
              {savedIndex >= 0 && <p className="text-sm text-muted">
                {canResume ? `Paused at step ${savedIndex + 1} of ${module.steps.length}`
                  : saved.status === "completed" ? "Completed" : "Skipped"}
              </p>}
              <details>
                <summary className="cursor-pointer text-sm font-medium text-primary">Read guide</summary>
                <dl className="mt-3 space-y-3 text-sm">
                  {module.steps.map(step => <div key={step.id}>
                    <dt className="font-semibold">{step.title}</dt>
                    <dd className="mt-1 text-muted">{step.description}</dd>
                  </div>)}
                </dl>
              </details>
              <div className="flex flex-wrap gap-2">
                {canResume && <button type="button" className={primary} aria-label={`Resume ${module.title}`}
                  onClick={() => start(module.id, module.steps[savedIndex])}>Resume</button>}
                <button type="button" className={canResume ? button : primary}
                  aria-label={`${savedIndex >= 0 ? "Restart" : "Start"} ${module.title}`}
                  onClick={() => start(module.id, first)}>{savedIndex >= 0 ? "Restart" : "Start"}</button>
                {saved?.status !== "skipped" && saved?.status !== "completed" && <button type="button" className={button} aria-label={`Skip ${module.title}`}
                  onClick={() => setProgress(saveProgress(key, module.id, { stepId: first.id, status: "skipped" }))}>Skip</button>}
              </div>
            </section>
          )
        })}
        {consumerMatch && <section className="space-y-3 rounded-xl border border-border bg-surface-secondary p-4">
          <h3 className="font-semibold">Consumer accounts and My Perks</h3>
          <Link href="/perks" className="inline-block text-sm text-primary hover:underline">Open My Perks for consumer help</Link>
        </section>}
        <a href="mailto:ahenry@thirdgenerationstudios.com" className="block text-sm text-primary hover:underline">Contact support</a>
        <p className="text-xs text-muted">Progress and hint preferences are saved in this browser.</p>
      </div>
    </dialog>
  )
}

function stepHref(step: WalkthroughStep, slug?: string) {
  return slug ? `/org/${slug}/${step.page}` : `/perks?view=${step.page}`
}

function saveProgress(key: string, moduleId: string, item: Progress) {
  const progress = { ...readProgress(key), [moduleId]: item }
  const value = JSON.stringify(progress)
  memory.set(key, value)
  try {
    localStorage.setItem(key, value)
  } catch {
    // Progress remains available for the session.
  }
  return progress
}
