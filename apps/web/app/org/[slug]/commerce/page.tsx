import Link from "next/link"
import { notFound } from "next/navigation"
import { BookOpen, FlaskConical, Globe2 } from "lucide-react"
import { session } from "@/app/lib/commercial"
import { StoreManager, type Product } from "./store-manager"

type Dashboard = {
  organizationId: string
  products: Product[]
}

export default async function CommercePage({ params, searchParams }: {
  params: Promise<{ slug: string }>
  searchParams: Promise<{ failed?: string }>
}) {
  const { slug } = await params
  const client = await session()
  const { data, error } = await client.rpc("commerce_get_dashboard", { p_slug: slug })
  if (error || !data) notFound()
  const dashboard = data as unknown as Dashboard
  const [store, simulation, rates, connections] = await Promise.all([
    client.rpc("commercial_store", { p_slug: slug }),
    client.rpc("commercial_previews", { p_slug: slug }),
    client.rpc("commerce_destination_rates", { p_slug: slug, p_data: { operation: "read" } }),
    client.from("catalog_website_connections").select("id,name,enabled")
      .eq("organization_id", dashboard.organizationId).order("name"),
  ])

  const failed = (await searchParams).failed
  const errorMessage = failed === "destination" ? "Choose a supported US destination. Enter shipping between $0 and $1,000 and an explicit tax rate between 0 and 2,000 basis points." :
    failed === "printify" ? "Check that read-only access is configured for this USD shop and that the fulfilled Printify order matches this order’s preparation ID and items." :
    "Change rejected. Check storefront access, product details and publication requirements."

  return <section className="cx">
    <header className="cx-between">
      <h1>Commerce</h1>
      <div className="cx-actions">
        <Link className="cx-button secondary" href={"/org/" + slug + "/catalog"}><BookOpen size={17} /> Catalog</Link>
        <Link data-tour="commerce-websites" className="cx-button secondary" href={"/org/" + slug + "/catalog/connections"}><Globe2 size={17} /> Websites</Link>
      </div>
    </header>
    <p className="cx-notice"><FlaskConical size={19} /> Digital and configured US physical checkout use Stripe test mode. Printify preparation exports order details for review.</p>
    {failed && <p className="cx-alert" role="alert">{errorMessage}</p>}
    {store.data ? <StoreManager slug={slug} organizationId={dashboard.organizationId} products={dashboard.products} store={store.data}
      simulation={simulation.data} rates={rates.data} connections={connections.data} /> :
      <p className="cx-alert" role="alert">Store management requires active workspace access.</p>}
  </section>
}
