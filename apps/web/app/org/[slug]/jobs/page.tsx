import Link from "next/link"
import { JobForm } from "@/app/components/crm/forms/job-form"
import { formatOrganizationDateTime } from "@/app/lib/dates"
import { Suspense } from "react"
import { RedirectToast } from "@/app/components/crm/ui/redirect-toast"
import { getWorkspaceAccess } from "@/app/lib/workspace-access"

type Props = {
  params: Promise<{ slug: string }>
  searchParams: Promise<{ estimateId?: string | string[] }>
}

const statusLabels: Record<string, string> = {
  scheduled: "Scheduled",
  in_progress: "In Progress",
  completed: "Completed",
  canceled: "Canceled",
}

const jobMessages = {
  created: "Job created successfully.",
  deleted: "Job deleted successfully.",
}
export default async function JobsPage({ params, searchParams }: Props) {
  const { slug } = await params
  const { estimateId: requestedEstimateId } = await searchParams

  const { organization, supabase, canManageBusiness } =
    await getWorkspaceAccess(slug)

  const [customersResult, estimatesResult, jobsResult] = await Promise.all([
    supabase
      .from("customers")
      .select("id, name, deleted_at")
      .eq("organization_id", organization.id)
      .order("name"),

    supabase
      .from("estimates")
      .select("id, customer_id")
      .eq("organization_id", organization.id)
      .eq("status", "accepted"),

    supabase
      .from("jobs")
      .select(
        `
          id,
          customer_id,
          estimate_id,
          title,
          status,
          scheduled_start,
          created_at
        `,
      )
      .eq("organization_id", organization.id)
      .order("created_at", { ascending: false }),
  ])

  if (customersResult.error) {
    throw new Error(customersResult.error.message)
  }

  if (estimatesResult.error) {
    throw new Error(estimatesResult.error.message)
  }

  if (jobsResult.error) {
    throw new Error(jobsResult.error.message)
  }

  const allCustomers = customersResult.data ?? []

  const customers = allCustomers.filter(
    (customer) => customer.deleted_at === null,
  )

  const availableCustomerIds = new Set(customers.map((customer) => customer.id))

  const jobs = jobsResult.data ?? []

  const usedEstimateIds = new Set(
    jobs
      .map((job) => job.estimate_id)
      .filter((id): id is string => id !== null),
  )

  const estimates = (estimatesResult.data ?? []).filter(
    (estimate) =>
      availableCustomerIds.has(estimate.customer_id) &&
      !usedEstimateIds.has(estimate.id),
  )

  const requestedEstimate =
    typeof requestedEstimateId === "string"
      ? estimates.find((estimate) => estimate.id === requestedEstimateId)
      : undefined

  const existingJob =
    typeof requestedEstimateId === "string"
      ? jobs.find((job) => job.estimate_id === requestedEstimateId)
      : undefined

  const customerNames = new Map(
    allCustomers.map((customer) => [customer.id, customer.name]),
  )

  const counts = {
    scheduled: jobs.filter((job) => job.status === "scheduled").length,
    inProgress: jobs.filter((job) => job.status === "in_progress").length,
    completed: jobs.filter((job) => job.status === "completed").length,
  }

  return (
    <div className="space-y-8">
      <Suspense fallback={null}>
        <RedirectToast messages={jobMessages} />
      </Suspense>

      <header>
        <p className="mb-2 font-mono text-xs font-medium uppercase tracking-widest text-primary">
          Operations management
        </p>

        <h1 className="font-mono text-3xl font-semibold tracking-tight text-foreground">
          Jobs
        </h1>

        <p className="mt-2 text-sm text-muted">
          Manage customer work and scheduling for {organization.name}.
        </p>
      </header>

      <div className="grid gap-4 sm:grid-cols-3">
        {[
          { label: "Scheduled", value: counts.scheduled },
          { label: "In progress", value: counts.inProgress },
          { label: "Completed", value: counts.completed },
        ].map((stat) => (
          <div
            key={stat.label}
            className="rounded-xl border border-border bg-surface p-5">
            <p className="font-mono text-xs font-medium uppercase tracking-wide text-muted">
              {stat.label}
            </p>

            <p className="mt-3 font-mono text-3xl font-semibold text-foreground">
              {stat.value}
            </p>
          </div>
        ))}
      </div>

      <section data-tour="job-list" className="space-y-5">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 className="font-mono text-lg font-semibold text-foreground">
              All jobs
            </h2>

            <p className="mt-1 text-sm text-muted">
              Track scheduled, active, and completed work.
            </p>
          </div>

          <span className="rounded-full border border-border bg-surface px-3 py-1 font-mono text-xs font-medium text-foreground">
            {jobs.length} total
          </span>
        </div>

        {jobs.length === 0 ? (
          <div className="rounded-xl border border-border bg-surface p-8 text-center">
            <p className="font-mono text-sm font-medium text-foreground">
              No jobs yet
            </p>

            <p className="mt-2 text-sm text-muted">
              {canManageBusiness
                ? "Create your first job using the form below."
                : "Jobs will appear here when a workspace owner or admin creates them."}
            </p>
          </div>
        ) : (
          <div className="divide-y divide-border overflow-hidden rounded-xl border border-border bg-surface">
            {jobs.map((job) => (
              <div
                key={job.id}
                className="flex flex-wrap items-center justify-between gap-4 p-5">
                <div className="min-w-0 space-y-2">
                  <Link
                    href={`/org/${slug}/jobs/${job.id}`}
                    className="font-medium text-foreground transition-colors hover:text-primary hover:underline">
                    {job.title}
                  </Link>

                  <p className="text-sm text-muted">
                    {customerNames.get(job.customer_id) ?? "Unknown customer"}
                  </p>

                  {job.scheduled_start && (
                    <p className="font-mono text-xs text-muted">
                      {formatOrganizationDateTime(
                        job.scheduled_start,
                        organization.timezone,
                      )}
                    </p>
                  )}
                </div>

                <span className="rounded-full bg-primary/10 px-3 py-1 font-mono text-xs font-medium text-primary">
                  {statusLabels[job.status] ?? job.status}
                </span>
              </div>
            ))}
          </div>
        )}
      </section>

      {canManageBusiness && (
        <section
          data-tour="job-create"
          id="create-job"
          className="rounded-xl border border-border bg-surface p-6">
          <div className="mb-6">
            <h2 className="font-mono text-lg font-semibold text-foreground">
              Create job
            </h2>

            <p className="mt-1 text-sm text-muted">
              Schedule new work for a customer or an accepted estimate.
            </p>
          </div>

          {existingJob ? (
            <div className="space-y-3">
              <p className="text-sm text-muted">
                This estimate already has a job.
              </p>

              <Link
                href={`/org/${slug}/jobs/${existingJob.id}`}
                className="inline-flex text-sm font-semibold text-primary hover:underline">
                View job →
              </Link>
            </div>
          ) : requestedEstimateId !== undefined && !requestedEstimate ? (
            <div className="space-y-3">
              <p role="status" className="text-sm text-muted">
                This estimate is unavailable for scheduling.
              </p>

              <Link
                href={`/org/${slug}/jobs#create-job`}
                className="inline-flex text-sm font-semibold text-primary hover:underline">
                Return to job creation →
              </Link>
            </div>
          ) : customers.length > 0 ? (
            <JobForm
              key={requestedEstimate?.id ?? "new-job"}
              slug={slug}
              timezone={organization.timezone}
              customers={customers}
              estimates={estimates}
              initialEstimate={requestedEstimate}
            />
          ) : (
            <div className="rounded-lg border border-dashed border-border bg-surface-secondary p-6">
              <p className="text-sm text-muted">
                Add a customer or restore one from Recently Deleted before
                creating a job.
              </p>

              <Link
                href={`/org/${slug}/customers`}
                className="mt-3 inline-flex text-sm font-semibold text-primary hover:underline">
                Go to customers →
              </Link>
            </div>
          )}
        </section>
      )}

      <div className="flex justify-end">
        <Link
          href={`/org/${slug}/customers`}
          className="text-sm font-medium text-primary hover:underline">
          View customers →
        </Link>
      </div>
    </div>
  )
}
