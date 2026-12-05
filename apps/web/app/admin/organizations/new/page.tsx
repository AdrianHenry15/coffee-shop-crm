import Link from "next/link"
import { CreateWorkspaceForm } from "../create-workspace-form"

export default function NewOrganizationPage() {
  const timezones = [
    ...new Set(["UTC", ...Intl.supportedValuesOf("timeZone")]),
  ].sort()

  return (
    <div className="max-w-2xl space-y-6">
      <header className="space-y-3">
        <Link
          href="/admin/organizations"
          className="text-sm text-muted hover:text-primary hover:underline">
          ← Organizations
        </Link>

        <h1 className="font-mono text-3xl font-semibold text-foreground">
          Prepare a client workspace
        </h1>

        <p className="text-sm leading-6 text-muted">
          Create a separate workspace for a client’s customers, catalog, and
          website inquiries. No client invitations are sent during setup.
        </p>
      </header>

      <div className="rounded-xl border border-border bg-surface p-6">
        <CreateWorkspaceForm timezones={timezones} />
      </div>
    </div>
  )
}
