import { StorefrontConnections, type StorefrontAccess } from "./storefront-connections"
import { manageStorefrontConnection } from "./storefront-actions"
import { stripeTestSetupMessage } from "@/app/lib/commerce/providers/stripe-test-accounts"
import Link from "next/link"
import { redirect } from "next/navigation"
import { getCatalogAccess } from "@/app/lib/catalog/access"
import { WebsiteConnectionManager } from "@/app/components/crm/catalog/website-connection-manager"
import {
  createWebsiteConnection,
  deleteWebsiteConnection,
  rotateWebsiteConnectionKey,
  setWebsiteConnectionEnabled,
} from "./actions"

export default async function WebsiteConnectionsPage({
  params,
}: {
  params: Promise<{ slug: string }>
}) {
  const { slug } = await params
  const { supabase, organization, canManage } = await getCatalogAccess(slug)

  if (!canManage) {
    redirect(`/org/${slug}/catalog`)
  }

  const { data: connections, error } = await supabase
    .from("catalog_website_connections")
    .select("id, name, enabled")
    .eq("organization_id", organization.id)
    .order("created_at", { ascending: false })

  if (error) {
    throw new Error("Unable to load website connections.")
  }

  const { data: access, error: accessError } = await supabase.rpc("commerce_manage_website_connection", {
    p_slug: slug, p_action: "read", p_data: {},
  })
  const storefrontAccess = access as unknown as {
    connections: StorefrontAccess[]
    stores: { id: string; name: string; status: string }[]
  } | null
  const setup = Object.fromEntries((storefrontAccess?.connections ?? []).map(connection =>
    [connection.id, stripeTestSetupMessage(connection.providerAccount)]))

  return (
    <div className="max-w-3xl space-y-8">
      <header className="space-y-3">
        <Link
          href={`/org/${slug}/catalog`}
          className="text-sm text-primary hover:underline">
          ← Catalog
        </Link>

        <h1 className="font-mono text-3xl font-semibold text-foreground">
          Website connections
        </h1>

        <p className="text-sm text-muted">
          Manage website access to the published catalog for{" "}
          {organization.name}.
        </p>

        <p className="text-sm text-muted">
          Use a separate connection for each website or environment.
          New connections start disabled.
        </p>
      </header>

      <WebsiteConnectionManager
        connections={connections ?? []}
        onCreate={createWebsiteConnection.bind(null, slug)}
        onSetEnabled={setWebsiteConnectionEnabled.bind(null, slug)}
        onRotate={rotateWebsiteConnectionKey.bind(null, slug)}
        onDelete={deleteWebsiteConnection.bind(null, slug)}
      />
      {accessError || !storefrontAccess ? (
        <p role="alert" className="text-sm text-destructive">Storefront settings are unavailable. Check that the workspace has active Commerce access.</p>
      ) : (
        <StorefrontConnections {...storefrontAccess} setup={setup}
          physicalEnabled={process.env.COMMERCE_PHYSICAL_CHECKOUT_ENABLED === "true"}
          manage={manageStorefrontConnection.bind(null, slug)} slug={slug} />
      )}
    </div>
  )
}