"use client"

import { ArrowLeft, Coffee, RotateCw } from "lucide-react"
import Link from "next/link"
import { useTransition } from "react"

type Props =
  | { kind: "not-found" }
  | { kind: "error"; retry: () => void }

export function ErrorScreen(props: Props) {
  const [retrying, startTransition] = useTransition()
  const notFound = props.kind === "not-found"

  return (
    <main className="grid min-h-dvh place-items-center bg-background px-4 py-10 text-foreground sm:px-8">
      <section
        aria-labelledby="error-heading"
        className="w-full max-w-lg rounded-2xl border border-border bg-surface p-5 shadow-sm sm:p-10">
        <div className="flex items-center gap-3 text-primary">
          <span className="grid size-10 shrink-0 place-items-center rounded-xl bg-primary/10">
            <Coffee aria-hidden="true" className="size-5" />
          </span>
          <span className="font-mono text-sm font-semibold">Coffeeshop</span>
        </div>

        <h1 id="error-heading" className="mt-6 text-2xl font-semibold tracking-tight sm:text-3xl">
          {notFound ? "Page not found" : "We couldn’t load this page"}
        </h1>
        <p className="mt-3 max-w-prose text-sm leading-relaxed text-muted sm:text-base">
          {notFound
            ? "This page is unavailable. Check the address or go back to the home page."
            : "Try loading the page again, or return home to continue."}
        </p>

        <div className="mt-7 flex flex-col gap-3 sm:flex-row">
          {props.kind === "error" && (
            <button
              type="button"
              disabled={retrying}
              onClick={() => startTransition(props.retry)}
              className="inline-flex min-h-11 items-center justify-center gap-2 rounded-lg bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground hover:opacity-90 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary disabled:opacity-60">
              <RotateCw aria-hidden="true" className="size-4" />
              {retrying ? "Trying again…" : "Try again"}
            </button>
          )}
          <Link
            href="/"
            className="inline-flex min-h-11 items-center justify-center gap-2 rounded-lg border border-border bg-surface px-4 py-2 text-sm font-medium hover:bg-surface-secondary focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary">
            <ArrowLeft aria-hidden="true" className="size-4" />
            Return home
          </Link>
        </div>
      </section>
    </main>
  )
}
