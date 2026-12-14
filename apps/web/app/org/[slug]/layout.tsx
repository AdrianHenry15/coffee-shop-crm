import { Sidebar } from "@/app/components/crm/sidebar"
import { CRMToaster } from "@/app/components/crm/ui/crm-toaster"
import {
  WorkspaceWalkthrough,
  WorkspaceWalkthroughWelcome,
} from "@/app/components/crm/workspace-walkthrough"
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

  const { data: platformAdministrator, error: platformAdminError } =
    await supabase
      .from("platform_admins")
      .select("role")
      .eq("user_id", userData.user.id)
      .maybeSingle()

  const canAccessPlatformAdmin =
    !platformAdminError &&
    !!platformAdministrator &&
    ["owner", "admin"].includes(platformAdministrator.role)

  const canManageEmployees = (memberships ?? []).some(
    (membership) =>
      membership.organization_id === organization.id &&
      ["owner", "admin"].includes(membership.role),
  )

  const organizations = (memberships ?? []).flatMap((membership) =>
    membership.organizations ? [membership.organizations] : [],
  )

  return (
    <div className="min-h-screen bg-background md:flex">
      <Sidebar
        canAccessPlatformAdmin={platformAdminRole !== null}
        canManageEmployees={canManageEmployees}
        canAccessPlatformAdmin={canAccessPlatformAdmin}
        currentSlug={slug}
        organizations={organizations}
      />

      <main className="min-w-0 flex-1 bg-background px-4 py-6 md:px-8 md:py-8 lg:px-10">
        <div className="mx-auto w-full max-w-7xl">
          <WorkspaceWalkthroughWelcome
            slug={slug}
            userId={userData.user.id}
            organizationId={organization.id}
            canManageBusiness={canManageEmployees}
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
      />
      <CRMToaster />
    </div>
  )
}
