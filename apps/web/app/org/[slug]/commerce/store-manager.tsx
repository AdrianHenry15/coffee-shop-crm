import { randomUUID } from "node:crypto"
import Link from "next/link"
import { redirect } from "next/navigation"
import { ArrowUpRight, Box, Globe2, PackageOpen, Plus, ShoppingBag, Store, Truck } from "lucide-react"
import type { Json } from "@coffeeshopcrm/database"
import { OptionalHint } from "@/app/components/crm/optional-hint"
import { Panel, Submit } from "@/app/components/commercial/panel"
import { Empty, Status } from "@/app/components/commercial/pieces"
import { ProductCarousel } from "@/app/components/crm/product-carousel"
import { fields, session } from "@/app/lib/commercial"
import { configuredPrintifyShops, synchronizePrintifyOrder } from "@/app/lib/commerce/server/printify-sync"
import { safeImage } from "@/app/lib/commerce/mockup"
import { commerceDestinations } from "@/app/lib/commerce/destinations"
import { dollars, shortDate, toCents } from "@/app/lib/money"
import { ProductPhoto } from "./product-photo"

type Choice = { id: string; name: string; status: string; provider?: string }
type Variant = Choice & {
  sku: string
  priceCents: number
  costCents: number | null
  attributes: { brand?: string; supplierSku?: string; supplierAvailable?: boolean; mockupUrls?: string[] }
}
export type Product = Choice & { storefront: string; variants: Variant[] }
type DestinationRate = { storefront_id: string; region: string; shipping_cents: number; tax_basis_points: number; tax_shipping: boolean }
type StoreData = {
  stores: Choice[]
  catalog: Choice[]
  suppliers: Choice[]
  mappingVariants: (Choice & { type: string })[]
  customers: Choice[]
  orders: {
    id: string; email: string; date: string; status: string; total: number; customer: string | null
    subtotal: number; shipping: number; tax: number; refunded?: number
    address?: { name: string; line1: string; line2: string; city: string; region: string; postalCode: string }
    items: { supplierShop?: string; fulfillmentId: string | null; carrier?: string; id: string; sku: string; quantity: number; type: string; fulfillment: string; shipping: string; tracking: string }[]
  }[]
}
type Simulation = {
  variants: Choice[]
  previews: { id: string; sku: string; quantity: number; cents: number; state: string; tracking: string; carrier: string }[]
}
type Change = (form: FormData) => Promise<void>
const options = (items: Choice[]) => items.map(item => <option key={item.id} value={item.id}>{item.name || "Customer " + item.id.slice(0,8)}</option>)

function ProductDetails({ product, change }: { product: Product; change: Change }) {
  return <div className="cx-stack">
    <div className="cx-between">
      <span>{product.storefront}</span><Status value={product.status} />
    </div>
    {product.variants.map(v => <article className="cx-row cx-stack" key={v.id}>
      <div className="cx-between"><h3>{v.name}</h3><Status value={v.status} /></div>
      <p>{v.sku} · {v.attributes.supplierAvailable === undefined ? "Supplier availability unknown" :
        v.attributes.supplierAvailable ? "Supplier available" : "Supplier unavailable"}</p>
      <div className="cx-grid cx-variant-stats">
        <div><p>Retail</p><strong>{dollars(v.priceCents)}</strong></div>
        <div><p>Cost</p><strong>{v.costCents == null ? "—" : dollars(v.costCents)}</strong></div>
        <div><p>Est. margin</p><strong>{v.costCents != null && v.priceCents > 0 ?
          ((v.priceCents - v.costCents) / v.priceCents * 100).toFixed(1) + "%" : "—"}</strong></div>
      </div>
      {product.status === "draft" && v.status === "draft" && <form action={change} className="cx-filter">
        <input type="hidden" name="variantId" value={v.id} />
        <label>Retail price (USD)<input name="price" aria-label={"Retail price for " + v.name}
          defaultValue={(v.priceCents / 100).toFixed(2)} type="number" min=".50" step=".01" max="999999.99" required /></label>
        <Submit value="price">Save price</Submit>
      </form>}
    </article>)}
    {product.status === "draft" && <>
      <details className="cx-card">
        <summary className="cursor-pointer font-medium">Add variant</summary>
        <form action={change} className="cx-form mt-4">
          <input type="hidden" name="id" value={product.id} />
          <label>Variant name<input required name="name" maxLength={200} /></label>
          <div className="cx-pair">
            <label>SKU<input required name="sku" maxLength={120} /></label>
            <label>Website brand<input required name="brand" maxLength={200} /></label>
          </div>
          <label>Fulfillment<select name="type">
            <option value="manual">Physical</option><option value="print_on_demand">Print on demand</option>
            <option value="digital">Digital</option>
          </select></label>
          <label>Retail price (USD)<input required name="amount" type="number" min=".50" step=".01" max="999999.99" /></label>
          <Submit value="variant">Save variant</Submit>
        </form>
      </details>
      {product.variants.length > 0 && <form action={change} className="cx-form">
        <input type="hidden" name="id" value={product.id} />
        <p>Publish to an active storefront. Digital variants need a ready asset. Print-on-demand variants need a supplier mapping.</p>
        <Submit value="publish">Publish product</Submit>
      </form>}
    </>}
    <p>Margins exclude shipping, taxes, fees and other expenses.</p>
  </div>
}

function Merchandise({ products, change }: { products: Product[]; change: Change }) {
  return <section className="cx-stack">
    <div className="cx-between">
      <h2 data-tour="commerce-merchandise">Merchandise</h2>
      <p>{products.length} products · {products.reduce((count, p) => count + p.variants.length,0)} variants</p>
    </div>
    <OptionalHint label="How Catalog products reach a website">
      Publish the Catalog item, add it to a storefront, then configure and publish the Commerce product.
      A connected website must use the appropriate product feed.
    </OptionalHint>
    {!products.length ? <div className="cx-card"><Empty icon={PackageOpen} title="Your storefront is ready for products">
      <p>Publish a product in Catalog, then add it to a storefront as a draft.</p>
    </Empty></div> : <ProductCarousel items={products.map(product => {
      const images = [...new Set(product.variants.flatMap(v => v.attributes.mockupUrls ?? [])
        .map(safeImage).filter((image): image is string => Boolean(image)))]
      const brand = product.variants[0]?.attributes.brand || product.storefront
      const parts = product.name.split("|")
      const normalize = (value: string) => value.trim().replace(/[‘’]/g, "'").toLowerCase()
      const title = parts.length > 1 && normalize(parts.at(-1)!) === normalize(brand)
        ? parts.slice(0,-1).join("|").trim() || product.name : product.name
      const first = product.variants[0]
      const last = product.variants.at(-1)
      return {
        id: product.id, name: product.name, status: product.status,
        card: <>
          <ProductPhoto title={title} status={product.status} images={images} />
          <div className="flex-1 space-y-2 p-5">
            <p className="merch-label line-clamp-1" title={brand}>{brand}</p>
            <h3 className="line-clamp-2" title={product.name}>{title}</h3>
            <div className="cx-between">
              <strong className="text-lg text-primary">{first && last ? dollars(first.priceCents) +
                (last.priceCents !== first.priceCents ? " – " + dollars(last.priceCents) : "") : "No price yet"}</strong>
              <small>{product.variants.length} {product.variants.length === 1 ? "variant" : "variants"}</small>
            </div>
          </div>
        </>,
        details: <ProductDetails product={product} change={change} />,
      }
    })} />}
  </section>
}

function Preview({ tests, change }: { tests: Simulation; change: Change }) {
  return <Panel label={<><Box size={18} /> Checkout preview</>} title="Physical checkout preview" secondary>
    <p>Simulate shipment and delivery using merchandise prices before tax and shipping. No payment or supplier order is created.</p>
    {tests.variants.length > 0 ? <form action={change} className="cx-form">
      <input type="hidden" name="item" value={randomUUID()} />
      <label>Variant<select name="carrier">{options(tests.variants)}</select></label>
      <label>Quantity<input name="tracking" type="number" defaultValue={1} min={1} max={100} required /></label>
      <Submit name="shipping" value="pending">Create preview</Submit>
    </form> : <p>Publish a physical product to start.</p>}
    {tests.previews.map(i => <form key={i.id} action={change} className="cx-form cx-row">
      <div className="cx-between"><strong>{i.quantity} × {i.sku}</strong><Status value={i.state} /></div>
      <p>{dollars(i.quantity * i.cents)} {i.carrier} {i.tracking}</p>
      <input type="hidden" name="item" value={i.id} />
      {i.state === "pending" && <>
        <label>Carrier<input name="carrier" required maxLength={100} /></label>
        <label>Tracking number<input name="tracking" required maxLength={255} /></label>
        <Submit name="shipping" value="shipped">Simulate shipment</Submit>
      </>}
      {i.state === "shipped" && <Submit name="shipping" value="delivered">Simulate delivery</Submit>}
    </form>)}
  </Panel>
}

export function StoreManager({ slug, organizationId, products, store, simulation, rates, connections }: {
  slug: string; organizationId: string; products: Product[]; store: Json; simulation: Json; rates: Json
  connections: { id: string; name: string; enabled: boolean }[] | null
}) {
  const { stores, catalog, suppliers, customers, orders, mappingVariants } = store as unknown as StoreData
  const printifyShops = configuredPrintifyShops(organizationId)
  const tests = simulation as unknown as Simulation | null

  async function change(form: FormData) {
    "use server"
    const client = await session()
    const values = fields(form)
    const target = "/org/" + slug + "/commerce"
    if (values.operation === "price") {
      const cents = toCents(values.price)
      if (!cents) redirect(target + "?failed=1")
      const { data, error } = await client.rpc("commerce_update_draft_price", {
        p_slug: slug, p_variant_id: values.variantId, p_price_cents: Number(cents),
      })
      redirect(target + (error || !data ? "?failed=1" : ""))
    }
    if (values.operation === "destination-save" || values.operation === "destination-remove") {
      const shipping = toCents(values.shippingAmount ?? "")
      if (values.operation === "destination-save" && (!shipping || !commerceDestinations.some(([code]) => code === values.region))) {
        redirect(target + "?failed=destination")
      }
      const { error } = await client.rpc("commerce_destination_rates", {
        p_slug: slug, p_data: { ...values, shipping, operation: values.operation === "destination-save" ? "save" : "remove" },
      })
      redirect(target + (error ? "?failed=destination" : ""))
    }
    if (values.operation === "printify-sync") {
      const synced = await synchronizePrintifyOrder(slug, values.id, values.orderRef)
      redirect(target + (synced ? "" : "?failed=printify"))
    }
    if (values.operation === "shipped" || values.operation === "delivered") {
      const { error } = await client.rpc("commerce_fulfillment_action", {
        p_slug: slug, p_id: values.id, p_action: values.operation, p_data: values,
      })
      redirect(target + (error ? "?failed=1" : ""))
    }
    const { error } = values.shipping
      ? await client.rpc("commercial_shipping", {
        p_slug: slug, p_item: values.item, p_state: values.shipping,
        p_carrier: values.carrier ?? "", p_tracking: values.tracking ?? "",
      })
      : await client.rpc("commercial_edit", { p_slug: slug, p_action: values.operation, p_data: values })
    redirect(target + (error ? "?failed=1" : ""))
  }

  return <>
    <section className="cx-stack">
      <div className="cx-between">
        <h2>Storefronts <span className="text-sm text-muted">{stores.length}</span></h2>
        <Panel tourTarget="commerce-store" label={<><Plus size={17} /> New storefront</>} title="Create storefront">
          <form action={change} className="cx-form">
            <label>Store name<input required name="name" maxLength={200} /></label>
            <label>Store slug<input required name="slug" placeholder="my-store" maxLength={120} pattern="[a-z0-9]+(-[a-z0-9]+)*" /></label>
            <p>Use lowercase letters, numbers and hyphens. New stores start as drafts.</p>
            <Submit value="store">Create storefront</Submit>
          </form>
        </Panel>
      </div>
      <div className="cx-grid">
        {stores.map(s => <article className="cx-card cx-tile cx-stack" key={s.id}>
          <div className="cx-between"><span className="cx-symbol"><Store size={21} /></span><Status value={s.status} /></div>
          <h3>{s.name}</h3>
          {s.status !== "archived" && <Panel label="Manage store" title={s.name} secondary>
            {s.status === "draft" && <form action={change} className="cx-form">
              <input type="hidden" name="id" value={s.id} />
              <p>Activate this storefront before publishing products.</p>
              <Submit value="activate">Activate storefront</Submit>
            </form>}
            {catalog.length ? <form action={change} className="cx-form">
              <input type="hidden" name="id" value={s.id} />
              <label>Published catalog product<select name="catalog">{options(catalog)}</select></label>
              <Submit value="product">Add draft product</Submit>
            </form> : <p>Publish a product in Catalog before adding it here.</p>}
            <h3>US shipping and tax</h3>
            <OptionalHint label="How rates are applied">
              Each configured destination uses a flat USD shipping charge and an explicit tax rate.
              Only configure states or territories where a single rate is appropriate for this storefront.
            </OptionalHint>
            {((rates ?? []) as unknown as DestinationRate[]).filter(rate => rate.storefront_id === s.id).map(rate =>
              <form action={change} className="cx-between" key={rate.region}>
                <input type="hidden" name="storefront" value={s.id} />
                <input type="hidden" name="region" value={rate.region} />
                <span>{rate.region} · {dollars(rate.shipping_cents)} shipping · {rate.tax_basis_points / 100}% tax{rate.tax_shipping ? " including shipping" : ""}</span>
                <Submit value="destination-remove">Remove {rate.region}</Submit>
              </form>)}
            <form action={change} className="cx-form">
              <input type="hidden" name="storefront" value={s.id} />
              <label>Destination state or territory<select name="region" required defaultValue="">
                <option value="" disabled>Choose destination</option>
                {commerceDestinations.map(([code, name]) => <option key={code} value={code}>{name}</option>)}
              </select></label>
              <label>Flat shipping (USD)<input name="shippingAmount" type="number" inputMode="decimal" min={0} max={1000} step=".01" required /></label>
              <label>Tax rate (basis points)<input name="tax" type="number" min={0} max={2000} required /></label>
              <p>Enter 825 for 8.25%. Enter zero only for an explicitly approved zero rate.</p>
              <label><input type="checkbox" name="taxShipping" /> Apply tax to shipping</label>
              <Submit value="destination-save">Save destination rate</Submit>
            </form>
            <Link className="cx-link" href={"/org/" + slug + "/catalog"}>Open Catalog</Link>
          </Panel>}
        </article>)}
        {!stores.length && <div className="cx-card cx-hero"><Empty icon={Store} title="Open your first storefront">
          <p>Create a store, add a published Catalog product and set up its variants.</p>
        </Empty></div>}
      </div>
    </section>
    <Merchandise products={products} change={change} />
    <section className="cx-card cx-stack">
      <div className="cx-between">
        <h2 data-tour="commerce-orders">Orders & fulfillment <span className="text-sm text-muted">{orders.length}</span></h2>
        {tests && <Preview tests={tests} change={change} />}
      </div>
      {!orders.length && <Empty icon={ShoppingBag} title="No orders yet"><p>Confirmed orders and shipment details will appear here.</p></Empty>}
      {orders.map(o => <article key={o.id} className="cx-row cx-between">
        <div><strong>{o.email}</strong><p>{shortDate(o.date)} · {o.items?.length ?? 0} items</p></div>
        <div className="cx-actions"><Status value={o.status} /><strong>{dollars(o.total)}</strong>
          <Panel title="Order details" label="View order" secondary>
            <div className="cx-between"><strong>{o.email}</strong><Status value={o.status} /></div>
            <p>{shortDate(o.date)} · {dollars(o.total)}</p>
            {!!o.refunded && <p>Refunded {dollars(o.refunded)}</p>}
            {o.address && <>
              <p>Merchandise {dollars(o.subtotal)} · Shipping {dollars(o.shipping)} · Tax {dollars(o.tax)}</p>
              <p>{o.address.name}<br />{o.address.line1} {o.address.line2}<br />
                {o.address.city}, {o.address.region} {o.address.postalCode}</p>
            </>}
            {o.items?.map(i => <div key={i.id} className="cx-row">
              <strong>{i.quantity} × {i.sku}</strong>
              <p>{i.type.replaceAll("_"," ")} · {i.shipping || i.fulfillment || "Unassigned"} {i.carrier} {i.tracking}</p>
              {i.supplierShop && printifyShops.includes(i.supplierShop) && i.fulfillmentId && i.type === "print_on_demand" && <form action={change} className="cx-form">
                <input type="hidden" name="id" value={i.fulfillmentId} />
                <label>Existing fulfilled Printify order ID<input name="orderRef" required maxLength={100} /></label>
                <Submit value="printify-sync">Sync cost and tracking</Submit>
              </form>}
              {i.fulfillmentId && i.fulfillment === "pending" && <>
                {i.type === "print_on_demand" && !i.shipping && <a className="cx-link" href={
                  "/org/" + slug + "/commerce/preparation/" + i.fulfillmentId
                }>Download Printify order details</a>}
                {!i.shipping && <form action={change} className="cx-form">
                  <input type="hidden" name="id" value={i.fulfillmentId} />
                  <label>Carrier<input name="carrier" maxLength={100} required /></label>
                  <label>Tracking number<input name="tracking" maxLength={255} required /></label>
                  <Submit value="shipped">Record shipment</Submit>
                </form>}
                {i.shipping === "shipped" && <form action={change} className="cx-form">
                  <input type="hidden" name="id" value={i.fulfillmentId} />
                  <Submit value="delivered">Record delivery</Submit>
                </form>}
              </>}
            </div>)}
            <form action={change} className="cx-form">
              <input type="hidden" name="id" value={o.id} />
              <label>CRM customer<select name="customer" defaultValue={o.customer ?? ""} required>
                <option value="">Select customer</option>{options(customers)}
              </select></label>
              <Submit value="link">Link customer</Submit>
              {o.customer && <button className="cx-button secondary" formNoValidate name="operation" value="unlink">Unlink customer</button>}
            </form>
          </Panel>
        </div>
      </article>)}
    </section>
    <div className="cx-pair cx-connections">
      <section className="cx-card cx-stack">
        <div className="cx-between">
          <h2>Suppliers</h2>
          <Panel tourTarget="commerce-supplier" label={<><Plus size={16} /> Add supplier</>} title="Add supplier" secondary>
            <form action={change} className="cx-form">
              <label>Supplier name<input required name="name" maxLength={200} /></label>
              <label>Provider<select name="provider"><option value="manual">Manual</option><option value="printify">Printify</option></select></label>
              <label>Account reference or Printify shop ID<input required name="account" maxLength={255} /></label>
              <Submit value="supplier">Save supplier</Submit>
            </form>
          </Panel>
        </div>
        {printifyShops.length ? <p>Read-only Printify sync configured for {printifyShops.length} USD shop{printifyShops.length === 1 ? "" : "s"}.</p> :
          <p>Printify preparation is available for mapped orders. Ask your operator to configure read-only sync for the shop to import existing costs and tracking.</p>}
        {suppliers.map(s => {
          const variants = mappingVariants.filter(variant =>
            s.provider === "printify" ? variant.type === "print_on_demand" : variant.status === "draft")
          return <div className="cx-row cx-between" key={s.id}>
          <div className="cx-actions"><span className="cx-symbol"><Truck size={20} /></span><strong>{s.name}</strong></div>
          {variants.length > 0 && <Panel label="Map variant" title={"Map variant to " + s.name} secondary>
            <form action={change} className="cx-form">
              <input type="hidden" name="supplier" value={s.id} />
              <label>Variant<select name="id">{options(variants)}</select></label>
              <label>Supplier product ID<input required name="product" maxLength={255} /></label>
              <label>Supplier variant ID<input required name="variant" maxLength={255} /></label>
              <label>Unit cost (USD)<input required type="number" name="amount" min={0} step=".01" /></label>
              <Submit value="mapping">Save mapping</Submit>
            </form>
          </Panel>}
        </div>
        })}
        {!suppliers.length && <Empty icon={Truck} title="No suppliers yet"><p>Add a supplier to map draft variants and costs.</p></Empty>}
      </section>
      <section className="cx-card cx-stack">
        <div className="cx-between">
          <h2>Website connections</h2>
          <Link href={"/org/" + slug + "/catalog/connections"} className="cx-link cx-actions">Manage <ArrowUpRight size={16} /></Link>
        </div>
        {connections?.map(c => <div className="cx-row cx-between" key={c.id}>
          <div className="cx-actions"><span className="cx-symbol"><Globe2 size={20} /></span><strong>{c.name}</strong></div>
          <Status value={c.enabled ? "enabled" : "disabled"} />
        </div>)}
        {connections === null ? <p role="alert">Website connections unavailable.</p> :
          !connections.length && <Empty icon={Globe2} title="No websites connected"><p>Add a website in Catalog to manage its access.</p></Empty>}
        <p>Commerce feeds require a separate storefront and brand scope.</p>
      </section>
    </div>
  </>
}
