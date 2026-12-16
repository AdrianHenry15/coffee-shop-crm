import Link from "next/link"

export default function AdminPage() {
  return (
    <div className="space-y-8">
      <div>
        <h1 className="text-3xl font-semibold">Platform Overview</h1>

        <p className="mt-2 text-muted">
          Manage Third Generation Studios clients and platform services.
        </p>
      </div>

      <div className="grid gap-4 md:grid-cols-2">
        <Link
          href="/admin/organizations"
          className="rounded-lg border border-border bg-surface p-6 transition-colors hover:bg-surface-secondary focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary">
          <h2 className="text-xl font-semibold">Organizations</h2>

          <p className="mt-2 text-sm text-muted">
            Find client workspaces and manage subscriptions, managed Partner
            access, and legacy benefits.
          </p>
        </Link>

        <Link
          href="/admin/feedback"
          className="rounded-lg border border-border bg-surface p-6 transition-colors hover:bg-surface-secondary focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary">
          <h2 className="text-xl font-semibold">Product Feedback</h2>

          <p className="mt-2 text-sm text-muted">
            Review submissions and update their status and priority.
          </p>
        </Link>

        <div className="rounded-lg border border-border bg-surface p-6">
          <h2 className="text-xl font-semibold">Platform Activity</h2>

          <p className="mt-2 text-sm text-muted">
            Administrative activity and benefit changes.
          </p>

          <p className="mt-4 text-xs text-muted">Coming soon</p>
        </div>
      </div>
    </div>
  )
}
