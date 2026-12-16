import Link from "next/link"
import { createClient } from "@/app/lib/supabase/server"

type SearchParams = {
  search?: string
  page?: string
}

const PAGE_SIZE = 20

export default async function OrganizationsPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>
}) {
  const params = await searchParams

  const search = (params.search ?? "").trim()
  const requestedPage = Number(params.page ?? "1")
  const page =
    Number.isSafeInteger(requestedPage) && requestedPage > 0 ? requestedPage : 1

  const supabase = await createClient()

  const { data, error } = await supabase.rpc("get_platform_organizations", {
    search_term: search,
    page_number: page,
    page_size: PAGE_SIZE,
  })

  if (error) {
    throw new Error("Unable to load organizations.")
  }

  const organizations = data ?? []
  const total = organizations[0]?.total_count ?? 0
  const totalPages = Math.ceil(total / PAGE_SIZE)

  function pageUrl(nextPage: number) {
    const query = new URLSearchParams()

    if (search) query.set("search", search)

    query.set("page", String(nextPage))

    return `/admin/organizations?${query.toString()}`
  }

  return (
    <div className="space-y-6">
      <div>
        <Link href="/admin" className="text-sm text-muted hover:underline">
          ← Administration
        </Link>

        <h1 className="mt-3 text-3xl font-semibold">Organizations</h1>

        <p className="mt-2 text-muted">
          Manage organizations across the TGS platform.
        </p>
      </div>

      <Link
        href="/admin/organizations/new"
        className="inline-flex rounded-lg bg-primary px-4 py-3 text-sm font-semibold text-primary-foreground hover:opacity-90">
        Create client workspace
      </Link>

      <form action="/admin/organizations" method="get" className="flex gap-2">
        <input
          name="search"
          type="search"
          aria-label="Search organizations"
          defaultValue={search}
          placeholder="Search organizations..."
          className="w-full min-w-0 max-w-md rounded-md border border-muted bg-surface px-3 py-2 text-foreground placeholder:text-muted focus-visible:outline-2 focus-visible:outline-primary"
        />

        <button
          type="submit"
          className="rounded-md bg-primary px-4 py-2 text-primary-foreground hover:bg-primary/90 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary">
          Search
        </button>
      </form>

      <div className="overflow-x-auto rounded-lg border border-border bg-surface">
        <table className="w-full text-left text-sm">
          <thead className="border-b border-border bg-surface-secondary text-foreground">
            <tr>
              <th className="px-4 py-3 font-medium">Organization</th>
              <th className="px-4 py-3 font-medium">Billing plan</th>
              <th className="px-4 py-3 font-medium">Legacy benefits</th>
              <th className="px-4 py-3 font-medium">Subscription</th>
              <th className="px-4 py-3 font-medium">Created</th>
            </tr>
          </thead>

          <tbody className="divide-y divide-border">
            {organizations.map((organization) => (
              <tr key={organization.organization_id}>
                <td className="px-4 py-4">
                  <Link
                    href={`/admin/organizations/${organization.organization_id}`}
                    className="font-medium hover:underline">
                    {organization.organization_name}
                  </Link>

                  <p className="mt-1 text-xs text-muted">
                    {organization.organization_slug}
                  </p>
                  <Link
                    href={`/admin/organizations/${organization.organization_id}#managed-partner-access`}
                    prefetch={false}
                    className="mt-2 inline-block text-xs font-medium text-primary underline underline-offset-4">
                    Managed Partner access
                    <span className="sr-only"> for {organization.organization_name}</span>
                  </Link>
                </td>

                <td className="px-4 py-4">{organization.plan_name ?? "—"}</td>

                <td className="px-4 py-4">
                  <span className="capitalize">
                    {organization.benefit_level.replace("_plus", "+")}
                  </span>
                </td>

                <td className="px-4 py-4 capitalize">
                  {organization.subscription_status?.replaceAll("_", " ") ??
                    "—"}
                </td>

                <td className="px-4 py-4">
                  {new Date(
                    organization.organization_created_at,
                  ).toLocaleDateString("en-US", {
                    timeZone: "UTC",
                  })}
                </td>
              </tr>
            ))}
          </tbody>
        </table>

        {organizations.length === 0 && (
          <div className="p-8 text-center text-muted">
            No organizations found.
          </div>
        )}
      </div>

      <div className="flex items-center justify-between">
        <p className="text-sm text-muted">
          {total} organization{total === 1 ? "" : "s"}
        </p>

        <div className="flex gap-2">
          {page > 1 && (
            <Link
              href={pageUrl(page - 1)}
              className="rounded-md border border-border bg-surface px-4 py-2 text-sm hover:bg-surface-secondary">
              Previous
            </Link>
          )}

          {page < totalPages && (
            <Link
              href={pageUrl(page + 1)}
              className="rounded-md border border-border bg-surface px-4 py-2 text-sm hover:bg-surface-secondary">
              Next
            </Link>
          )}
        </div>
      </div>
    </div>
  )
}
