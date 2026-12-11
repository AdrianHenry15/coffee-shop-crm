import type { ReactNode } from "react"
import Link from "next/link"

import {
  FEEDBACK_CATEGORY_LABELS,
  FEEDBACK_STATUS_LABELS,
  isFeedbackCategory,
  isFeedbackStatus,
} from "@/lib/feedback"

type FeedbackEntryProps = {
  title: string
  description: string
  category: string
  status: string
  createdAt: string
  headingId?: string
  workspaceName?: string
  children?: ReactNode
}

const submittedDate = new Intl.DateTimeFormat("en-US", {
  dateStyle: "medium",
  timeZone: "UTC",
})

export function FeedbackEntry({
  title,
  description,
  category,
  status,
  createdAt,
  headingId,
  workspaceName,
  children,
}: FeedbackEntryProps) {
  return (
    <article className="min-w-0 space-y-3 rounded-lg border border-border bg-surface p-4 sm:p-5">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-muted">
        <span>
          {isFeedbackCategory(category)
            ? FEEDBACK_CATEGORY_LABELS[category]
            : "Feedback"}
        </span>
        <time dateTime={createdAt}>
          {submittedDate.format(new Date(createdAt))}
        </time>
        {workspaceName && <span className="wrap-anywhere">{workspaceName}</span>}
      </div>
      <div className="flex flex-wrap items-start justify-between gap-x-4 gap-y-2">
        <h3 id={headingId} className="min-w-0 text-base font-semibold wrap-anywhere">
          {title}
        </h3>
        <span className="rounded-full bg-surface-secondary px-3 py-1 text-xs font-medium">
          {isFeedbackStatus(status) ? FEEDBACK_STATUS_LABELS[status] : "Unknown status"}
        </span>
      </div>
      <p className="text-sm leading-6 wrap-anywhere whitespace-pre-wrap">
        {description}
      </p>
      {children}
    </article>
  )
}

type FeedbackListProps = {
  items: ReactNode[]
  page: number
  path: string
  hasMore: boolean
  failed: boolean
  emptyMessage: string
  errorMessage: string
}

const paginationLink =
  "rounded-md border border-border bg-surface px-4 py-2 text-sm font-medium hover:bg-surface-secondary focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary"

export function FeedbackList({
  items,
  page,
  path,
  hasMore,
  failed,
  emptyMessage,
  errorMessage,
}: FeedbackListProps) {
  const currentPath = page === 1 ? path : `${path}?page=${page}`

  if (failed) {
    return (
      <div className="space-y-2 rounded-lg border border-border bg-surface p-4">
        <p role="alert">{errorMessage}</p>
        <a href={currentPath} className="text-sm font-medium text-primary underline">
          Try again
        </a>
      </div>
    )
  }

  return (
    <>
      {items.length > 0 ? (
        <ul className="space-y-3">{items}</ul>
      ) : (
        <p className="rounded-lg border border-border bg-surface p-4 text-sm text-muted">
          {page === 1 ? emptyMessage : "There is no feedback on this page."}
        </p>
      )}
      {(page > 1 || hasMore) && (
        <nav aria-label="Feedback pages" className="flex flex-wrap items-center gap-3">
          <span className="text-sm text-muted">Page {page}</span>
          {page > 1 && (
            <Link
              href={page === 2 || items.length === 0 ? path : `${path}?page=${page - 1}`}
              className={paginationLink}
            >
              {items.length === 0 ? "First page" : "Previous page"}
            </Link>
          )}
          {hasMore && (
            <Link href={`${path}?page=${page + 1}`} className={paginationLink}>
              Next page
            </Link>
          )}
        </nav>
      )}
    </>
  )
}
