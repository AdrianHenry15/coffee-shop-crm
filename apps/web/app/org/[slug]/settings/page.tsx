import { getOrganization } from "@/lib/organizations"
import { createClient } from "@/app/lib/supabase/server"
import { OrganizationSettings } from "@/app/components/crm/organization-settings"
import { OrganizationProfile } from "@/app/components/crm/organization-profile"
import { OrganizationMembers } from "@/app/components/crm/organization-members"
import { OrganizationSubscription } from "@/app/components/crm/organization-subscription"
import { OrganizationPlans } from "@/app/components/crm/organization-plans"
import { OrganizationInvitations } from "@/app/components/crm/organization-invitations"
import { getAuthConfig } from "@/app/lib/auth/config"
import { OrganizationLeadForm } from "@/app/components/crm/organization-lead-form"
import { WebsiteLeadConnections } from "@/app/components/crm/website-lead-connections"
import Link from "next/link"

type Props = {
  params: Promise<{ slug: string }>
}

export default async function SettingsPage({ params }: Props) {
  const { slug } = await params
  const organization = await getOrganization(slug)
  const supabase = await createClient()

  const [
    { data: subscriptionUsage, error: subscriptionError },
    { data: hasPartnerAccess, error: partnerAccessError },
  ] = await Promise.all([
    supabase.rpc("get_organization_subscription_usage", {
      org_uuid: organization.id,
    }),
    supabase.rpc("has_organization_crm_partner_access", {
      org_uuid: organization.id,
    }),
  ])

  if (subscriptionError || partnerAccessError) {
    throw new Error("Unable to load subscription usage")
  }

  const { data: billingPlans, error: plansError } = hasPartnerAccess
    ? { data: [], error: null }
    : await supabase.from("billing_plans").select("*")

  if (plansError) {
    throw new Error("Unable to load billing plans")
  }

  const planOrder = ["free", "starter", "pro"]

  const sortedPlans = (billingPlans ?? []).sort(
    (a, b) => planOrder.indexOf(a.id) - planOrder.indexOf(b.id),
  )

  const {
    data: { user },
    error: authError,
  } = await supabase.auth.getUser()

  if (authError || !user) {
    throw new Error("Authentication required")
  }

  const { data: membership, error: membershipError } = await supabase
    .from("organization_members")
    .select("role")
    .eq("organization_id", organization.id)
    .eq("user_id", user.id)
    .eq("status", "active")
    .maybeSingle()

  if (membershipError || !membership) {
    throw new Error("Unable to verify workspace access.")
  }

  const { data: members, error: membersError } = await supabase
    .from("organization_members")
    .select("id, user_id, role, status")
    .eq("organization_id", organization.id)
    .order("created_at", { ascending: true })

  if (membersError) {
    console.error("Organization members query failed:", membersError)
    throw new Error(membersError.message)
  }

  const memberIds = (members ?? []).map((member) => member.user_id)

  const { data: profiles, error: profilesError } = memberIds.length
    ? await supabase
        .from("profiles")
        .select("id, first_name, last_name")
        .in("id", memberIds)
    : { data: [], error: null }

  if (profilesError) {
    throw new Error("Unable to load member profiles")
  }

  const membersWithProfiles = (members ?? []).map((member) => {
    const profile = profiles?.find((profile) => profile.id === member.user_id)

    return {
      ...member,
      name:
        [profile?.first_name, profile?.last_name].filter(Boolean).join(" ") ||
        null,
    }
  })

  const canEdit = membership?.role === "owner"

  const canManageLeadForm = ["owner", "admin"].includes(membership.role)

  const { data: leadForm, error: leadFormError } = canManageLeadForm
    ? await supabase
        .from("organization_lead_forms")
        .select("id, enabled, title")
        .eq("organization_id", organization.id)
        .maybeSingle()
    : { data: null, error: null }

  if (leadFormError) {
    throw new Error("Unable to load contact form settings.")
  }

  const { data: websiteLeadConnections, error: websiteLeadConnectionsError } =
    canManageLeadForm
      ? await supabase.rpc("list_website_lead_connections", {
          p_organization_id: organization.id,
        })
      : { data: [], error: null }

  if (websiteLeadConnectionsError) {
    throw new Error("Unable to load website inquiry connections.")
  }

  const publicSiteUrl = canManageLeadForm ? getAuthConfig().siteUrl : ""
  const { data: invitations, error: invitationsError } = canEdit
    ? await supabase.rpc("list_organization_invitations", {
        p_organization_id: organization.id,
      })
    : { data: [], error: null }

  if (invitationsError) {
    throw new Error("Unable to load workspace invitations.")
  }

  return (
    <main className="mx-auto max-w-5xl space-y-8">
      <header>
        <p className="mb-2 font-mono text-xs font-medium uppercase tracking-widest text-primary">
          Workspace management
        </p>

        <h1 className="font-mono text-3xl font-semibold tracking-tight text-foreground">
          Organization settings
        </h1>

        <p className="mt-2 text-sm text-muted">
          Manage your organization, team, and subscription for{" "}
          {organization.name}.
        </p>
        <Link
          href="#subscription-billing"
          className="mt-3 inline-block text-sm font-medium text-primary underline underline-offset-4">
          Subscription &amp; billing
        </Link>
      </header>

      <div className="space-y-8">
        <section data-tour="settings-profile" className="space-y-4">
          <div>
            <h2 className="font-mono text-lg font-semibold text-foreground">
              Organization
            </h2>

            <p className="mt-1 text-sm text-muted">
              Manage your business profile and workspace preferences.
            </p>
          </div>

          <div className="space-y-5">
            <OrganizationProfile
              slug={slug}
              profile={organization}
              canEdit={canEdit}
            />

            <OrganizationSettings
              canEdit={canEdit}
              slug={slug}
              timezone={organization.timezone}
            />
          </div>
        </section>

        {canManageLeadForm && (
          <section
            data-tour="settings-lead-capture"
            className="space-y-4 border-t border-border pt-8">
            <div>
              <h2 className="font-mono text-lg font-semibold text-foreground">
                Lead capture
              </h2>

              <p className="mt-1 text-sm text-muted">
                Collect inquiries through a shareable contact form.
              </p>
            </div>

            <OrganizationLeadForm
              slug={slug}
              siteUrl={publicSiteUrl}
              initialForm={leadForm}
            />

            <WebsiteLeadConnections
              slug={slug}
              siteUrl={publicSiteUrl}
              connections={websiteLeadConnections ?? []}
              formConfigured={leadForm !== null}
              formEnabled={leadForm?.enabled ?? false}
            />
          </section>
        )}

        <section
          data-tour="settings-billing"
          className="space-y-4 border-t border-border pt-8">
          <div className="flex flex-wrap items-start justify-between gap-3">
            <div>
              <h2
                id="subscription-billing"
                tabIndex={-1}
                className="scroll-mt-6 font-mono text-lg font-semibold text-foreground">
                Subscription & billing
              </h2>

              <p className="mt-1 text-sm text-muted">
                {hasPartnerAccess
                  ? "Review your Partner plan and resource usage."
                  : "Review your current plan, usage, and available upgrades."}
              </p>
            </div>
            {canEdit && (
              <Link
                className="text-sm font-medium text-primary underline underline-offset-4"
                href={`/org/${slug}/billing`}
                prefetch={false}>
                View billing details
              </Link>
            )}
          </div>

          <div className="space-y-5">
            <OrganizationSubscription
              usage={subscriptionUsage ?? []}
              hasPartnerAccess={hasPartnerAccess === true}
            />

            {!hasPartnerAccess && subscriptionUsage?.[0] && (
              <OrganizationPlans
                plans={sortedPlans}
                currentPlanId={subscriptionUsage[0].plan_id}
              />
            )}
          </div>
        </section>

        <section
          data-tour="settings-team"
          className="space-y-4 border-t border-border pt-8">
          <div>
            <h2 className="font-mono text-lg font-semibold text-foreground">
              Team members
            </h2>

            <p className="mt-1 text-sm text-muted">
              View and manage the people who have access to your organization.
            </p>
          </div>

          <OrganizationMembers
            members={membersWithProfiles}
            currentUserId={user.id}
            slug={slug}
            canManage={canEdit}
          />

          {canEdit && (
            <OrganizationInvitations
              slug={slug}
              invitations={invitations ?? []}
            />
          )}
        </section>
      </div>
    </main>
  )
}
