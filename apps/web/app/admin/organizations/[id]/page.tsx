import Link from "next/link"
import { notFound } from "next/navigation"
import { createClient } from "@/app/lib/supabase/server"
import { GrantPartnerButton } from "./grant-partner-button"
import { MaintenanceForm } from "./maintenance-form"
import { RevokePartnerButton } from "./revoke-partner-button"
import { ManagedPartnerGrantForm, ManagedPartnerRevokeButton } from "./managed-partner-controls"

function formatDate(value: string | null) {
  if (!value) return "Not set"

  return new Date(value).toLocaleDateString("en-US", {
    year: "numeric",
    month: "short",
    day: "numeric",
    timeZone: "UTC",
  })
}

function formatBenefit(value: string) {
  switch (value) {
    case "partner_plus":
      return "Partner+"
    case "partner":
      return "Partner"
    default:
      return "Standard"
  }
}

function formatUtcTime(value: string) {
  return new Date(value).toISOString().slice(0, 16).replace("T", " ") + " UTC"
}

export default async function OrganizationDetailsPage({
  params,
}: {
  params: Promise<{ id: string }>
}) {
  const { id } = await params

  const supabase = await createClient()

  const { data: organization, error } = await supabase
    .rpc("get_platform_organization_details", {
      org_uuid: id,
    })
    .single()

  if (error?.code === "PGRST116") {
    notFound()
  }

  if (error) {
    throw new Error("Unable to load organization details.")
  }

  if (!organization) {
    notFound()
  }

  const { data: managedGrants, error: grantsError } = await supabase.rpc(
    "list_platform_crm_partner_grants",
    { org_uuid: organization.organization_id },
  )

  return (
    <div className="space-y-8">
      <div>
        <Link
          href="/admin/organizations"
          className="text-sm text-muted hover:underline">
          ← Organizations
        </Link>

        <h1 className="mt-4 text-3xl font-semibold">
          {organization.organization_name}
        </h1>

        <p className="mt-2 text-sm text-muted">
          {organization.organization_slug}
        </p>
      </div>

      <div className="grid gap-4 md:grid-cols-2">
        <section className="space-y-4 rounded-lg border border-border bg-surface p-4 sm:p-6">
          <div>
            <h2 className="text-lg font-semibold">Subscription</h2>

            <p className="text-sm text-muted">
              Current CRM billing plan and subscription status
            </p>
          </div>

          <div>
            <p className="text-sm text-muted">Plan</p>

            <p className="mt-1 text-xl font-semibold">
              {organization.plan_name ?? "No plan"}
            </p>
          </div>

          <div>
            <p className="text-sm text-muted">Status</p>

            <p className="mt-1 capitalize">
              {organization.subscription_status?.replaceAll("_", " ") ??
                "Unknown"}
            </p>
          </div>
        </section>

        <section className="space-y-4 rounded-lg border border-border bg-surface p-4 sm:p-6">
          <div>
            <h2 className="text-lg font-semibold">Legacy Partner benefits</h2>

            <p className="text-sm text-muted">
              Manage legacy capacity benefits here.
            </p>
          </div>

          <div>
            <p className="text-sm text-muted">Current level</p>

            <p className="mt-1 text-xl font-semibold">
              {formatBenefit(organization.benefit_level)}
            </p>
          </div>

          <div>
            <p className="text-sm text-muted">Legacy grant date</p>

            <p className="mt-1">
              {formatDate(organization.partner_granted_at)}
            </p>
          </div>

          {organization.benefit_level === "standard" && (
            <GrantPartnerButton organizationId={organization.organization_id} />
          )}
          {organization.partner_granted_at && (
            <RevokePartnerButton
              organizationId={organization.organization_id}
              organizationName={organization.organization_name}
            />
          )}
        </section>
      </div>

      <section className="space-y-4 rounded-lg border border-border bg-surface p-4 sm:p-6">
        <h2
          id="managed-partner-access"
          tabIndex={-1}
          className="scroll-mt-6 text-lg font-semibold">
          Managed CRM Partner access
        </h2>
        <p className="text-sm text-muted">
          Grant workspace access covered by a Third Generation Studios agreement.
        </p>
        {grantsError ? (
          <p role="alert">Unable to load managed Partner grants.</p>
        ) : (
          <>
            {managedGrants?.length ? (
              <ul className="divide-y divide-border">
                {managedGrants.map((grant) => (
                  <li key={grant.grant_id} className="space-y-1 py-3">
                    <p className="break-all font-medium">{grant.agreement_ref}</p>
                    <p className="text-sm capitalize">{grant.status}</p>
                    <p className="text-sm">Starts {formatUtcTime(grant.starts_at)}</p>
                    <p className="text-sm">
                      {grant.ends_at === null ? "Ongoing · No expiration date" : `Ends ${formatUtcTime(grant.ends_at)}`}
                    </p>
                    {(grant.status === "active" || grant.status === "scheduled") && (
                      <ManagedPartnerRevokeButton
                        organizationId={organization.organization_id}
                        grantId={grant.grant_id}
                      />
                    )}
                  </li>
                ))}
              </ul>
            ) : (
              <p className="text-sm">No managed Partner grants.</p>
            )}
            <ManagedPartnerGrantForm organizationId={organization.organization_id} />
          </>
        )}
      </section>

      <section className="space-y-4 rounded-lg border border-border bg-surface p-4 sm:p-6">
        <div>
          <h2 className="text-lg font-semibold">Legacy maintenance window</h2>

          <p className="text-sm text-muted">
            An active window provides legacy Partner+ capacity benefits.
          </p>
        </div>

        <div className="grid gap-4 sm:grid-cols-2">
          <div>
            <p className="text-sm text-muted">Starts</p>

            <p className="mt-1">
              {formatDate(organization.maintenance_starts_at)}
            </p>
          </div>

          <div>
            <p className="text-sm text-muted">Ends</p>

            <p className="mt-1">
              {formatDate(organization.maintenance_ends_at)}
            </p>
          </div>

          {organization.partner_granted_at && (
            <MaintenanceForm
              organizationId={organization.organization_id}
              startDate={organization.maintenance_starts_at}
              endDate={organization.maintenance_ends_at}
            />
          )}
        </div>
      </section>

      <section className="space-y-4 rounded-lg border border-border bg-surface p-4 sm:p-6">
        <h2 className="text-lg font-semibold">Organization Information</h2>

        <dl className="space-y-3 text-sm">
          <div>
            <dt className="text-muted">Organization ID</dt>

            <dd className="mt-1 break-all font-mono">
              {organization.organization_id}
            </dd>
          </div>

          <div>
            <dt className="text-muted">Created</dt>

            <dd className="mt-1">
              {formatDate(organization.organization_created_at)}
            </dd>
          </div>
        </dl>
      </section>
    </div>
  )
}
