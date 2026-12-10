import type { Metadata } from "next"
import Link from "next/link"
import { redirect } from "next/navigation"

import { FeedbackEntry, FeedbackList } from "@/app/components/feedback/feedback-list"
import { getFeedbackPage, sliceFeedbackPage } from "@/app/lib/feedback/pagination"
import { requireCurrentLegalAcceptance } from "@/app/lib/legal/access"
import { createClient } from "@/app/lib/supabase/server"
import { isFeedbackPriority, isFeedbackStatus } from "@/lib/feedback"

import { TriageForm } from "./triage-form"

export const metadata: Metadata = { title: "Product Feedback Inbox" }

export default async function AdminFeedbackPage({
  searchParams,
}: {
  searchParams: Promise<{ page?: string | string[] }>
}) {
  const supabase = await createClient()
  const { data: { user }, error: authError } = await supabase.auth.getUser()

  if (authError || !user) {
    redirect("/login")
  }

  await requireCurrentLegalAcceptance()

  const { data: administrator, error: adminError } = await supabase
    .from("platform_admins")
    .select("role")
    .eq("user_id", user.id)
    .maybeSingle()

  if (adminError || !administrator || !["owner", "admin"].includes(administrator.role)) {
    redirect("/dashboard")
  }

  const { page, start, end } = getFeedbackPage((await searchParams).page)
  const { data, error } = await supabase
    .from("product_feedback")
    .select("id, organization_id, title, description, category, status, priority, created_at, organizations(name)")
    .order("created_at", { ascending: false })
    .order("id", { ascending: false })
    .range(start, end)

  const { rows, hasMore } = sliceFeedbackPage(data ?? [], page)

  return (
    <div className="space-y-6">
      <header className="space-y-3">
        <Link
          href="/admin"
          className="inline-flex text-sm font-medium text-primary hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary"
        >
          ← Platform overview
        </Link>
        <h1 className="text-3xl font-semibold">Product Feedback Inbox</h1>
        <p className="text-muted">Review workspace submissions and update their status and priority.</p>
      </header>

      <section aria-labelledby="feedback-inbox-heading" className="space-y-4">
        <h2 id="feedback-inbox-heading" className="text-xl font-semibold">Submissions</h2>
        <FeedbackList
          page={page}
          path="/admin/feedback"
          hasMore={hasMore}
          failed={Boolean(error)}
          emptyMessage="No product feedback has been submitted yet."
          errorMessage="Unable to load the feedback inbox."
          items={rows.map((row) => {
            const headingId = `feedback-title-${row.id}`

            return (
              <li key={row.id}>
                <FeedbackEntry
                  title={row.title}
                  description={row.description}
                  category={row.category}
                  status={row.status}
                  createdAt={row.created_at}
                  headingId={headingId}
                  workspaceName={row.organizations?.name ?? `Workspace ${row.organization_id}`}
                >
                  {isFeedbackStatus(row.status) && isFeedbackPriority(row.priority) ? (
                    <TriageForm
                      id={row.id}
                      headingId={headingId}
                      status={row.status}
                      priority={row.priority}
                    />
                  ) : (
                    <p role="alert" className="text-sm text-muted">
                      This submission’s status or priority could not be loaded.
                    </p>
                  )}
                </FeedbackEntry>
              </li>
            )
          })}
        />
      </section>
    </div>
  )
}
