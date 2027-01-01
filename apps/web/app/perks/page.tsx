import { createHash, randomUUID } from "node:crypto"
import { manualExtraction } from "@/app/lib/receipt-extraction"
import Link from "next/link"
import { redirect } from "next/navigation"
import { fields, formStyle, panel, session, usd } from "@/app/lib/commercial"

type Receipt = { id: string; merchant: string; purchased: string; cents: number }
type Portal = {
  name: string | null
  receipts: Receipt[]
  programs: {
    slug: string; name: string; code: string; balance: number
    offers: { id: string; title: string; cost: number; ends: string; purchase_required: boolean }[]
    orders: { id: string; date: string; total: number; claimed: boolean }[]
    history: { title: string; date: string; expires: string | null; points: number }[]
  }[]
}

async function save(form: FormData) {
  "use server"
  const client = await session()
  const values = fields(form)
  let path: string | undefined
  const bucket = client.storage.from("consumer-receipts")
  if (values.operation === "receipt") {
    const { data } = await client.auth.getUser()
    const file = form.get("image")
    if (!data.user || !(file instanceof File) || file.size > 4194304 || !file.size) redirect("/perks?failed=1")
    const bytes = Buffer.from(await file.arrayBuffer())
    const valid = (file.type === "image/png" && bytes.subarray(0,8).toString("hex") === "89504e470d0a1a0a")
      || (file.type === "image/jpeg" && bytes.subarray(0,3).toString("hex") === "ffd8ff")
      || (file.type === "image/webp" && bytes.toString("ascii",0,4) === "RIFF" && bytes.toString("ascii",8,12) === "WEBP")
    if (!valid) redirect("/perks?failed=1")
    const extracted = await manualExtraction(bytes, file.type)
    values.merchant ||= extracted.merchant ?? ""
    values.date ||= extracted.date ?? ""
    values.cents ||= String(extracted.cents ?? "")
    values.id = randomUUID()
    values.digest = createHash("sha256").update(bytes).digest("hex")
    path = data.user.id + "/" + values.id
    const { error } = await bucket.upload(path, bytes, { contentType: file.type })
    if (error) redirect("/perks?failed=1")
  }
  const { error } = await client.rpc("consumer_portal", { p_action: values.operation, p_data: values })
  if (error && path && error.code) await bucket.remove([path])
  redirect(error ? "/perks?failed=1" : "/perks")
}

function ReceiptForm({ receipt }: { receipt?: Receipt }) {
  return <form action={save} className={formStyle}>
    {receipt ? <input type="hidden" name="id" value={receipt.id} /> :
      <label>Receipt image<input className="block" name="image" type="file" required accept="image/jpeg,image/png,image/webp" /></label>}
    <label>Merchant<input className="block" name="merchant" required defaultValue={receipt?.merchant} /></label>
    <label>Date<input className="block" type="date" name="date" required defaultValue={receipt?.purchased} /></label>
    <label>Amount in cents<input className="block" type="number" name="cents" min={1} required defaultValue={receipt?.cents} /></label>
    <button name="operation" value={receipt ? "correct" : "receipt"}>{receipt ? "Save correction" : "Save receipt"}</button>
  </form>
}

async function Downloads({ order }: { order: string }) {
  if (process.env.COMMERCE_DIGITAL_DELIVERY_ENABLED !== "true") return null
  const client = await session()
  const { data } = await client.rpc("consumer_downloads", { p_order: order })
  if (!Array.isArray(data)) return null
  return data.map(asset => {
    if (!asset || typeof asset !== "object" || Array.isArray(asset) || typeof asset.entitlementId !== "string") return null
    return <a className="underline" key={asset.entitlementId} href={"/perks/download?order=" + order + "&asset=" + asset.entitlementId}>Download {String(asset.name)}</a>
  })
}

export default async function Perks({ searchParams }: { searchParams: Promise<{ failed?: string }> }) {
  const client = await session()
  const { data, error } = await client.rpc("consumer_portal", { p_action: "read", p_data: {} })
  if (error || !data) return <p>Unable to load your perks.</p>
  const portal = data as unknown as Portal
  return <main className="mx-auto max-w-5xl space-y-5 p-5">
    <Link href="/dashboard">Coffeeshop</Link>
    <h1 className="text-3xl font-semibold">My perks</h1>
    {(await searchParams).failed && <p role="alert">Unable to save. Check eligibility, duplicate receipts and the details you entered.</p>}
    <form action={save} className={formStyle}>
      <label>Display name<input className="block" required name="name" defaultValue={portal.name ?? ""} /></label>
      <button name="operation" value="profile">Save profile</button>
    </form>
    <form action={save} className={formStyle}>
      <label>Merchant slug<input className="block" required name="slug" /></label>
      <label>Referral code<input className="block" name="referral" /></label>
      <label><input type="checkbox" required name="consent" /> Allow matching my confirmed purchases by verified email for this merchant.</label>
      <button name="operation" value="join">Join program</button>
    </form>
    {portal.programs.map(p => <section key={p.slug} className={panel}>
      <h2 className="text-xl font-semibold">{p.name} · {p.balance} points</h2>
      <p className="break-all">Referral code {p.code}</p>
      <form action={save} className={formStyle}>
        <input type="hidden" name="slug" value={p.slug} />
        <button name="operation" value="leave">Withdraw consent</button>
      </form>
      <h3 className="font-semibold">Available offers</h3>
      {!p.offers.length && <p>No offers available.</p>}
      {p.offers.map(o => <form key={o.id} action={save} className={formStyle}>
        <input type="hidden" name="slug" value={p.slug} /><input type="hidden" name="id" value={o.id} />
        <span>{o.title} · {o.cost} points · Until {o.ends} {o.purchase_required && "· Purchase required"}</span>
        <button name="operation" value="redeem" disabled={o.cost > p.balance || (o.purchase_required && !p.orders.length)}>Redeem</button>
      </form>)}
      <h3 className="font-semibold">Confirmed test purchases</h3>
      {!p.orders.length && <p>No purchases yet.</p>}
      {p.orders.map(o => <form key={o.id} action={save} className={formStyle}>
        <input type="hidden" name="slug" value={p.slug} /><input type="hidden" name="id" value={o.id} />
        <span>{o.date.slice(0,10)} · {usd(o.total)}</span>
        <Downloads order={o.id} />
        {o.claimed ? "Points claimed" : <button name="operation" value="earn">Claim points</button>}
      </form>)}
      <h3 className="font-semibold">Points and redemptions</h3>
      {p.history.map((h,i) => <p key={i}>{h.date.slice(0,10)} · {h.title} · {h.points} points {h.expires && "· Expires " + h.expires.slice(0,10)}</p>)}
    </section>)}
    <section className={panel}>
      <h2 className="font-semibold">Receipt history</h2>
      <p>Enter the details from your image. Receipts do not earn points.</p>
      <ReceiptForm />
      {portal.receipts.map(r => <details key={r.id}>
        <summary>{r.merchant} · {r.purchased} · {usd(r.cents)}</summary>
        <a className="underline" href={"/perks/receipt/" + r.id}>View image</a>
        <ReceiptForm receipt={r} />
      </details>)}
    </section>
  </main>
}
