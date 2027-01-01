import { randomUUID } from "node:crypto"
import { redirect } from "next/navigation"
import { fields, formStyle, panel, session, usd } from "@/app/lib/commercial"

type Choice = { id: string; name: string; status: string }
type Store = {
  stores: Choice[]
  catalog: Choice[]
  suppliers: Choice[]
  customers: Choice[]
  orders: {
    id: string; email: string; date: string; status: string; total: number; customer: string | null
    items: { id: string; sku: string; quantity: number; type: string; fulfillment: string; shipping: string; tracking: string }[]
  }[]
}

function options(items: Choice[]) {
  return items.map(item => <option key={item.id} value={item.id}>{item.name}</option>)
}

export async function StoreManager({ slug, products }: {
  slug: string
  products: (Choice & { variants: Choice[] })[]
}) {
  const client = await session()
  const { data, error } = await client.rpc("commercial_store", { p_slug: slug })
  if (error || !data) return <p>Store management requires active workspace access.</p>
  const store = data as unknown as Store
  const { data: simulation } = await client.rpc("commercial_previews", { p_slug: slug })
  const tests = simulation as unknown as {
    variants: Choice[]
    previews: { id: string; sku: string; quantity: number; cents: number; state: string; tracking: string; carrier: string }[]
  } | null
  const drafts = products.filter(p => p.status === "draft")
  const variants = drafts.flatMap(p => p.variants.filter(v => v.status === "draft").map(v => ({ ...v, name: p.name + " / " + v.name })))

  async function change(form: FormData) {
    "use server"
    const client = await session()
    const values = fields(form)
    const { error } = values.shipping
      ? await client.rpc("commercial_shipping", {
        p_slug: slug, p_item: values.item, p_state: values.shipping,
        p_carrier: values.carrier ?? "", p_tracking: values.tracking ?? "",
      })
      : await client.rpc("commercial_edit", { p_slug: slug, p_action: values.operation, p_data: values })
    redirect("/org/" + slug + "/commerce" + (error ? "?failed=1" : "") + "#manage")
  }

  return <section id="manage" className={panel}>
    <details open>
      <summary className="cursor-pointer font-semibold">Manage storefronts and products</summary>
      <div className="mt-4 space-y-4">
        <form action={change} className={formStyle}>
          <input required name="name" placeholder="Store name" aria-label="Store name" />
          <input required name="slug" placeholder="store-slug" aria-label="Store slug" />
          <button name="operation" value="store">Create storefront</button>
        </form>
        {store.stores.map(s => <form key={s.id} action={change} className={formStyle}>
          <input type="hidden" name="id" value={s.id} />
          <span>{s.name} · {s.status}</span>
          {s.status === "draft" && <button name="operation" value="activate">Activate</button>}
          {s.status !== "archived" && store.catalog.length > 0 && <>
            <select name="catalog" aria-label="Published catalog product">{options(store.catalog)}</select>
            <button name="operation" value="product">Add draft product</button>
          </>}
        </form>)}
        {!store.catalog.length && <p>Publish a catalog product before adding it to a storefront.</p>}
        {drafts.map(p => <div key={p.id} className={panel}>
          <h3>{p.name}</h3>
          <form action={change} className={formStyle}>
            <input type="hidden" name="id" value={p.id} />
            <input required name="name" placeholder="Variant name" aria-label="Variant name" />
            <input required name="sku" placeholder="SKU" aria-label="SKU" />
            <input required name="brand" placeholder="Website brand" aria-label="Website brand" />
            <select name="type" aria-label="Fulfillment type">
              <option value="manual">Physical</option><option value="print_on_demand">Print on demand</option>
              <option value="digital">Digital</option>
            </select>
            <input required type="number" name="cents" min={50} max={99999999} placeholder="Price in cents" aria-label="Price in cents" />
            <button name="operation" value="variant">Add variant</button>
          </form>
          {p.variants.length > 0 && <form action={change} className={formStyle}>
            <input type="hidden" name="id" value={p.id} />
            <button name="operation" value="publish">Publish product</button>
          </form>}
        </div>)}
        <form action={change} className={formStyle}>
          <input required name="name" placeholder="Supplier name" aria-label="Supplier name" />
          <input required name="account" placeholder="Account reference" aria-label="Account reference" />
          <button name="operation" value="supplier">Add supplier</button>
        </form>
        {variants.length > 0 && store.suppliers.length > 0 && <form action={change} className={formStyle}>
          <select name="id" aria-label="Draft variant">{options(variants)}</select>
          <select name="supplier" aria-label="Supplier">{options(store.suppliers)}</select>
          <input required name="product" placeholder="Supplier product ID" aria-label="Supplier product ID" />
          <input required name="variant" placeholder="Supplier variant ID" aria-label="Supplier variant ID" />
          <input required type="number" name="cents" min={0} placeholder="Cost in cents" aria-label="Cost in cents" />
          <button name="operation" value="mapping">Map supplier</button>
        </form>}
      </div>
    </details>
    {tests && <details>
      <summary className="cursor-pointer font-semibold">Physical checkout preview</summary>
      <p>Simulate a shipment using merchandise prices before shipping and tax. No payment or supplier order is created.</p>
      {tests.variants.length > 0 ? <form action={change} className={formStyle}>
        <input type="hidden" name="item" value={randomUUID()} />
        <select name="carrier" aria-label="Variant">{options(tests.variants)}</select>
        <label>Quantity<input name="tracking" type="number" defaultValue={1} min={1} max={100} required /></label>
        <button name="shipping" value="pending">Create preview</button>
      </form> : <p>Publish a physical product to start.</p>}
      {tests.previews.map(i => <form key={i.id} action={change} className={formStyle}>
        <span>{i.quantity} × {i.sku} · {usd(i.quantity*i.cents)} · {i.state} {i.carrier} {i.tracking}</span>
        <input type="hidden" name="item" value={i.id} />
        {i.state === "pending" && <>
          <input name="carrier" required placeholder="Carrier" aria-label="Carrier" />
          <input name="tracking" required placeholder="Tracking number" aria-label="Tracking number" />
          <button name="shipping" value="shipped">Simulate shipment</button>
        </>}
        {i.state === "shipped" && <button name="shipping" value="delivered">Simulate delivery</button>}
      </form>)}
    </details>}
    <details open>
      <summary className="cursor-pointer font-semibold">Orders and fulfillment · {store.orders.length}</summary>
      {store.orders.map(o => <article key={o.id} className="mt-4 space-y-2 break-words">
        <p>{o.email} · {o.date.slice(0,10)} · {usd(o.total)} · {o.status}</p>
        {o.items?.map((i, index) => <p key={index}>
          <span>{i.quantity} × {i.sku} · {i.type} · {i.fulfillment || "Unassigned"} {i.shipping} {i.tracking}</span>
        </p>)}
        <form action={change} className={formStyle}>
          <input type="hidden" name="id" value={o.id} />
          <select name="customer" aria-label="CRM customer" defaultValue={o.customer ?? ""} required>
            <option value="">Select CRM customer</option>{options(store.customers)}
          </select>
          <button name="operation" value="link">Link customer</button>
          {o.customer && <button formNoValidate name="operation" value="unlink">Unlink</button>}
        </form>
      </article>)}
      {!store.orders.length && <p>No orders yet.</p>}
    </details>
  </section>
}
