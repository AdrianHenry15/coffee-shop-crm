import type { Metadata } from "next"
import { redirect } from "next/navigation"

import { FeedbackEntry, FeedbackList } from "@/app/components/feedback/feedback-list"
import { getFeedbackPage, sliceFeedbackPage } from "@/app/lib/feedback/pagination"
import { createClient } from "@/app/lib/supabase/server"
import { getOrganization } from "@/lib/organizations"

import { FeedbackForm } from "./feedback-form"

export const metadata: Metadata = { title: "Feedback Center" }

export default async function WorkspaceFeedbackPage({
  params,
  searchParams,
}: {
  params: Promise<{ slug: string }>
  searchParams: Promise<{ page?: string | string[] }>
}) {
  const { slug } = await params
  const { page, start, end } = getFeedbackPage((await searchParams).page)
  const organization = await getOrganization(slug)
  const supabase = await createClient()
  const { data: { user }, error: authError } = await supabase.auth.getUser()

  if (authError || !user) {
    redirect("/login")
  }

  const { data: membership, error: membershipError } = await supabase
    .from("organization_members")
    .select("id")
    .eq("organization_id", organization.id)
    .eq("user_id", user.id)
    .eq("status", "active")
    .maybeSingle()

  const canUseFeedback = !membershipError && Boolean(membership)
  const history = canUseFeedback
    ? await supabase
        .from("product_feedback")
        .select("id, title, description, category, status, created_at")
        .eq("organization_id", organization.id)
        .eq("submitted_by", user.id)
        .order("created_at", { ascending: false })
        .order("id", { ascending: false })
        .range(start, end)
    : null

  const { rows, hasMore } = sliceFeedbackPage(history?.data ?? [], page)

  return (
    <div className="space-y-6">
      <header className="space-y-2">
        <h1 className="text-3xl font-semibold">Feedback Center</h1>
        <p className="text-muted">Share product feedback and track your submissions in this workspace.</p>
      </header>

      {canUseFeedback ? (
        <div className="grid items-start gap-6 xl:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]">
          <section
            aria-labelledby="feedback-submit-heading"
            className="min-w-0 space-y-4 rounded-lg border border-border bg-surface p-4 sm:p-6"
          >
            <h2 id="feedback-submit-heading" className="text-xl font-semibold">
              Submit feedback
            </h2>
            <FeedbackForm key={organization.id} slug={organization.slug} />
          </section>
          <section aria-labelledby="feedback-history-heading" className="min-w-0 space-y-4">
            <h2 id="feedback-history-heading" className="text-xl font-semibold">
              Your submissions
            </h2>
            <FeedbackList
              page={page}
              path={`/org/${organization.slug}/feedback`}
              hasMore={hasMore}
              failed={Boolean(history?.error)}
              emptyMessage="You haven’t submitted feedback in this workspace yet."
              errorMessage="Unable to load your submissions."
              items={rows.map((row) => (
                <li key={row.id}>
                  <FeedbackEntry
                    title={row.title}
                    description={row.description}
                    category={row.category}
                    status={row.status}
                    createdAt={row.created_at}
                  />
                </li>
              ))}
            />
          </section>
        </div>
      ) : (
        <p
          role={membershipError ? "alert" : undefined}
          className="rounded-lg border border-border bg-surface p-4 text-sm"
        >
          {membershipError
            ? "Unable to verify workspace membership. Refresh the page to try again."
            : "An active workspace membership is required to submit or view feedback here."}
        </p>
      )}
    </div>
  )
}
