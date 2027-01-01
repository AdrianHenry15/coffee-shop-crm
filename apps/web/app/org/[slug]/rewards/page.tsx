import { redirect } from "next/navigation"
import { fields, formStyle, panel, session } from "@/app/lib/commercial"

type Program = {
  program: { points_per_dollar: number; budget: number; expiry_days: number | null; referral_points: number } | null
  issued: number
  offers: { id: string; title: string; cost: number; starts: string; ends: string; capacity: number; used: number; purchase_required: boolean }[]
}

export default async function Rewards({ params, searchParams }: {
  params: Promise<{ slug: string }>
  searchParams: Promise<{ failed?: string }>
}) {
  const { slug } = await params
  const client = await session()
  const { data, error } = await client.rpc("reward_admin", { p_slug: slug, p_action: "read", p_data: {} })
  if (error || !data) return <p>Rewards requires active workspace access.</p>
  const { program, issued, offers } = data as unknown as Program
  async function save(form: FormData) {
    "use server"
    const client = await session()
    const values = fields(form)
    const { error } = await client.rpc("reward_admin", { p_slug: slug, p_action: values.operation, p_data: values })
    redirect("/org/" + slug + "/rewards" + (error ? "?failed=1" : ""))
  }

  return <main className="space-y-5">
    <h1 className="text-3xl font-semibold">Rewards & perks</h1>
    {(await searchParams).failed && <p role="alert">Check dates, limits and committed points.</p>}
    <section className={panel}>
      <h2 className="font-semibold">Merchant-funded points</h2>
      <p>{issued} points issued. Points have no cash value. Confirmed test purchases qualify during testing.</p>
      <form action={save} className={formStyle}>
        <label>Points per dollar<input className="block" type="number" name="rate" required min={1} max={1000} defaultValue={program?.points_per_dollar ?? 1} /></label>
        <label>Lifetime budget<input className="block" type="number" name="budget" required min={issued} max={1000000000} defaultValue={program?.budget ?? 0} /></label>
        <label>Referral bonus<input className="block" type="number" name="referral" required min={0} max={100000} defaultValue={program?.referral_points ?? 0} /></label>
        <label>Expiry in days<input className="block" type="number" name="days" placeholder="Never" min={1} max={3650} defaultValue={program?.expiry_days ?? ""} /></label>
        <button name="operation" value="program">Save program</button>
      </form>
      {program && <p>Share workspace slug <strong>{slug}</strong> with customers joining through My perks.</p>}
    </section>
    {program && <section className={panel}>
      <h2 className="font-semibold">Offers</h2>
      <form action={save} className={formStyle}>
        <label>Offer<input className="block" name="title" required maxLength={200} /></label>
        <label>Point cost<input className="block" name="cost" type="number" min={0} required defaultValue={0} /></label>
        <label>Starts<input className="block" name="starts" type="date" required /></label>
        <label>Ends<input className="block" name="ends" type="date" required /></label>
        <label>Redemption limit<input className="block" name="capacity" type="number" required min={1} /></label>
        <label><input name="purchase" type="checkbox" /> Purchase required</label>
        <button name="operation" value="offer">Create offer</button>
      </form>
      {offers.map(o => <p key={o.id}>{o.title} · {o.cost} points · {o.starts} – {o.ends} · {o.used}/{o.capacity} redeemed {o.purchase_required && "· Purchase required"}</p>)}
      {!offers.length && <p>No offers yet.</p>}
    </section>}
  </main>
}
