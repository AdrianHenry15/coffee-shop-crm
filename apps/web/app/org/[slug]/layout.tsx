import { Sidebar } from "@/app/components/crm/sidebar"
import { CRMToaster } from "@/app/components/crm/ui/crm-toaster"
import { WorkspaceWalkthrough } from "@/app/components/crm/workspace-walkthrough"
import { FirstRunTour } from "@/app/components/crm/first-run-tour"
import { HintPreferences } from "@/app/components/crm/optional-hint"
import { createClient } from "@/app/lib/supabase/server"
import { getPlatformAdminRole } from "@/app/lib/platform-admin-access"
import { getOrganization } from "@/lib/organizations"

export default async function OrganizationLayout({
  children,
  params,
}: {
  children: React.ReactNode
  params: Promise<{ slug: string }>
}) {
  const { slug } = await params

  // RLS verifies access to this organization.
  const organization = await getOrganization(slug)

  const supabase = await createClient()

  const { data: userData, error: authError } = await supabase.auth.getUser()

  if (authError || !userData.user) {
    throw new Error("Authentication required.")
  }

  const [{ data: memberships, error }, platformAdminRole] = await Promise.all([
    supabase
      .from("organization_members")
      .select("organization_id, role, organizations(id, name, slug)")
      .eq("user_id", userData.user.id)
      .eq("status", "active"),
    getPlatformAdminRole(supabase, userData.user.id),
  ])

  if (error) {
    throw new Error("Unable to load workspaces.")
  }

  const canManageEmployees = (memberships ?? []).some(
    (membership) =>
      membership.organization_id === organization.id &&
      ["owner", "admin"].includes(membership.role),
  )

  const canManageBilling = (memberships ?? []).some(member =>
    member.organization_id === organization.id && member.role === "owner",
  )

  const organizations = (memberships ?? []).flatMap((membership) =>
    membership.organizations ? [membership.organizations] : [],
  )

  return (
    <HintPreferences userId={userData.user.id}>
      <div className="workspace-shell min-h-screen md:flex">
        <Sidebar
          canAccessPlatformAdmin={platformAdminRole !== null}
          canManageEmployees={canManageEmployees}
          canManageBilling={canManageBilling}
          currentSlug={slug}
          organizations={organizations}
        />

        <main className="min-w-0 flex-1 bg-background px-4 py-6 md:px-8 md:py-8 lg:px-10">
          <div className="mx-auto w-full max-w-7xl">
            <FirstRunTour
              slug={slug}
              userId={userData.user.id}
              organizationId={organization.id}
            />

            {children}
          </div>
        </main>
        <WorkspaceWalkthrough
          key={`${userData.user.id}:${organization.id}`}
          slug={slug}
          userId={userData.user.id}
          organizationId={organization.id}
          canManageBusiness={canManageEmployees}
          canManageBilling={canManageBilling}
        />
        <CRMToaster />
      </div>
    </HintPreferences>
  )
}
