"use client"

import Link from "next/link"
import { useRouter } from "next/navigation"
import { useState } from "react"

type FirstRunTourProps = {
  slug: string
  startOpen: boolean
}

const steps = [
  {
    title: "Welcome to CoffeeShop",
    description:
      "Start with one customer and follow their work from the first inquiry through an estimate and a completed job.",
  },
  {
    title: "Capture your first lead",
    description:
      "Add a potential customer in Leads and track your follow-up. Owners and admins can also enable a shareable contact form under Settings → Lead capture.",
    href: "leads",
    linkLabel: "Open Leads",
  },
  {
    title: "Build your customer directory",
    description:
      "Convert a qualified lead into a customer, or add a customer directly. Open their record to keep contact details, notes, and activity together.",
    href: "customers",
    linkLabel: "Open Customers",
  },
  {
    title: "Prepare and send an estimate",
    description:
      "Owners and admins can create an estimate and add line items. Send a review link so the customer can accept or decline without an account. Sending locks the line items.",
    href: "estimates",
    linkLabel: "Open Estimates",
  },
  {
    title: "Schedule the work",
    description:
      "Open an accepted estimate and choose Schedule job. Owners and admins can create jobs and assign employees. Track the work through In progress and Completed.",
    href: "jobs",
    linkLabel: "Open Jobs",
  },
  {
    title: "Set up your team",
    description:
      "Owners can invite teammates who need to sign in. Owners and admins can add employee records for job assignments without giving those employees a login. Reopen this tour from the dashboard whenever you need it.",
    href: "settings",
    linkLabel: "Open Settings",
  },
]

export function FirstRunTour({ slug, startOpen }: FirstRunTourProps) {
  const router = useRouter()
  const [open, setOpen] = useState(startOpen)
  const [stepIndex, setStepIndex] = useState(0)

  const step = steps[stepIndex]

  function closeTour() {
    setOpen(false)
    router.replace(`/org/${slug}/dashboard`, { scroll: false })
  }

  return (
    <>
      <button
        type="button"
        onClick={() => {
          setStepIndex(0)
          setOpen(true)
        }}
        className="fixed bottom-4 right-4 z-40 rounded-full bg-primary px-4 py-2 text-sm font-medium text-primary-foreground shadow-lg hover:opacity-90">
        Take the tour
      </button>

      {open && (
        <div
          className="fixed inset-0 z-100 flex items-center justify-center bg-black/60 p-4"
          onMouseDown={(event) => {
            if (event.target === event.currentTarget) closeTour()
          }}>
          <section
            role="dialog"
            aria-modal="true"
            aria-labelledby="first-run-tour-title"
            className="w-full max-w-lg rounded-2xl border border-border bg-surface p-6 text-foreground shadow-2xl">
            <div className="flex items-start justify-between gap-4">
              <div>
                <p className="font-mono text-xs uppercase tracking-widest text-primary">
                  CoffeeShopCRM tour · {stepIndex + 1} of {steps.length}
                </p>

                <h2
                  id="first-run-tour-title"
                  className="mt-3 font-mono text-2xl font-semibold">
                  {step.title}
                </h2>
              </div>

              <button
                type="button"
                aria-label="Close tour"
                onClick={closeTour}
                className="rounded-md px-2 py-1 text-muted hover:bg-surface-secondary hover:text-foreground">
                Close
              </button>
            </div>

            <p className="mt-4 text-sm leading-6 text-muted">
              {step.description}
            </p>

            {"href" in step && step.href && "linkLabel" in step && (
              <Link
                href={`/org/${slug}/${step.href}`}
                className="mt-4 inline-block text-sm font-medium text-primary hover:underline">
                {step.linkLabel} →
              </Link>
            )}

            <div className="mt-6 flex items-center justify-between gap-3 border-t border-border pt-5">
              <button
                type="button"
                onClick={closeTour}
                className="text-sm text-muted hover:text-foreground">
                Skip tour
              </button>

              <div className="flex gap-2">
                {stepIndex > 0 && (
                  <button
                    type="button"
                    onClick={() => setStepIndex((current) => current - 1)}
                    className="rounded-lg border border-border px-4 py-2 text-sm hover:bg-surface-secondary">
                    Back
                  </button>
                )}

                {stepIndex < steps.length - 1 ? (
                  <button
                    type="button"
                    onClick={() => setStepIndex((current) => current + 1)}
                    className="rounded-lg bg-primary px-4 py-2 text-sm font-medium text-primary-foreground hover:opacity-90">
                    Next
                  </button>
                ) : (
                  <button
                    type="button"
                    onClick={closeTour}
                    className="rounded-lg bg-primary px-4 py-2 text-sm font-medium text-primary-foreground hover:opacity-90">
                    Finish
                  </button>
                )}
              </div>
            </div>
          </section>
        </div>
      )}
    </>
  )
}
