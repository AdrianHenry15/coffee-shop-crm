import { redirect } from "next/navigation"
import { CalendarDays, Gift, Plus, Settings2, Sparkles, UsersRound } from "lucide-react"
import { OptionalHint } from "@/app/components/crm/optional-hint"
import { Panel, Submit } from "@/app/components/commercial/panel"
import { fields, session } from "@/app/lib/commercial"
import { shortDate } from "@/app/lib/money"
import { Offers, type Offer } from "./offers"

type Program = {
  program: { points_per_dollar: number; budget: number; expiry_days: number | null; referral_points: number; discoverable: boolean } | null
  activity: { id: string; date: string; kind: string; points: number }[]
  issued: number
  offers: Offer[]
}

export default async function Rewards({ params, searchParams }: {
  params: Promise<{ slug: string }>
  searchParams: Promise<{ failed?: string }>
}) {
  const { slug } = await params
  const client = await session()
  const { data, error } = await client.rpc("reward_admin", { p_slug: slug, p_action: "read", p_data: {} })
  if (error || !data) return <p role="alert">Rewards requires active workspace access.</p>
  const { program, issued, offers, activity } = data as unknown as Program
  const today = new Date().toISOString().slice(0,10)
  const percent = program?.budget ? Math.min(100, issued / program.budget * 100) : 0
  async function save(form: FormData) {
    "use server"
    const client = await session()
    const values = fields(form)
    const { error } = await client.rpc("reward_admin", { p_slug: slug, p_action: values.operation, p_data: values })
    redirect("/org/" + slug + "/rewards" + (error ? "?failed=1" : ""))
  }

  const settings = <Panel tourTarget="rewards-program" title={program ? "Program settings" : "Start a rewards program"}
    label={program ? <><Settings2 size={18} /> Program settings</> : <><Plus size={18} /> Set up rewards</>} secondary={!!program}>
    <p>Choose how members earn points and set a lifetime limit for the program. Points have no cash value.</p>
    <form action={save} className="cx-form">
      <label>Points per dollar<input type="number" name="rate" required min={1} max={1000} defaultValue={program?.points_per_dollar ?? 1} /></label>
      <label>Lifetime point budget<input type="number" name="budget" required min={issued} max={1000000000} defaultValue={program?.budget ?? 0} /></label>
      <label>Referral bonus<input type="number" name="referral" required min={0} max={100000} defaultValue={program?.referral_points ?? 0} /></label>
      <label>Expiry in days<input type="number" name="days" placeholder="Never" min={1} max={3650} defaultValue={program?.expiry_days ?? ""} /></label>
      <OptionalHint label="How the points budget works">
        The budget caps lifetime points issued by your program. Refunds reduce available points without restoring the issuance budget.
      </OptionalHint>
      <p>Expiry applies to future credits. A zero budget still allows free perks.</p>
      <Submit value="program">Save program</Submit>
    </form>
  </Panel>

  return <section className="cx">
    <header className="cx-between">
      <h1>Rewards & perks</h1>
      {program && settings}
    </header>
    {(await searchParams).failed && <p role="alert" className="cx-alert">Check the dates and limits. The budget must cover points already issued.</p>}
    {!program ? <>
      <section className="cx-card cx-hero cx-welcome">
        <span className="cx-symbol"><Sparkles size={24} /></span>
        <h2>Give customers a reason to return</h2>
        <p>Set a budget for purchase rewards, invite members with your workspace slug and create offers that fit your business.</p>
        {settings}
      </section>
      <div className="cx-grid">
        <article className="cx-card cx-stack"><span className="cx-symbol"><Gift size={22} /></span>
          <h3>Start with a free perk</h3><p>Members can redeem a zero-point offer even with an empty balance.</p>
        </article>
        <article className="cx-card cx-stack"><span className="cx-symbol"><Sparkles size={22} /></span>
          <h3>Reward purchases</h3><p>Members claim points on confirmed test purchases matched to their verified email.</p>
        </article>
        <article className="cx-card cx-stack"><span className="cx-symbol"><UsersRound size={22} /></span>
          <h3>Invite new members</h3><p>Members can share a referral code. A qualifying first claim can earn their referrer a bonus.</p>
        </article>
      </div>
    </> : <>
      <div className="cx-performance">
        <section className="cx-card cx-hero cx-stack">
          <div className="cx-between"><h2>Point budget</h2><span className="cx-symbol"><Sparkles size={22} /></span></div>
          <div className="cx-pair">
            <div><p>Available</p><strong className="cx-value large">{(program.budget - issued).toLocaleString("en-US")}</strong></div>
            <div><p>Issued</p><strong className="cx-value large">{issued.toLocaleString("en-US")}</strong></div>
          </div>
          <div className="cx-meter"><span style={{width: percent + "%"}} /></div>
          <div className="cx-between"><p>{percent.toFixed(1)}% issued</p><p>{program.budget.toLocaleString("en-US")} lifetime points</p></div>
        </section>
        <section className="cx-card cx-stack">
          <h2>Program rules</h2>
          <div className="cx-between"><span className="cx-actions"><Sparkles size={18} />Per dollar</span><strong>{program.points_per_dollar} points</strong></div>
          <div className="cx-between"><span className="cx-actions"><UsersRound size={18} />Referral bonus</span><strong>{program.referral_points} points</strong></div>
          <div className="cx-between"><span className="cx-actions"><CalendarDays size={18} />Point expiry</span><strong>{program.expiry_days ? program.expiry_days + " days" : "Never"}</strong></div>
          <p>Confirmed test purchases qualify. Points have no cash value.</p>
        </section>
      </div>
      <section className="cx-card cx-between">
        <div><h3>Invite customers</h3><p>Share this merchant slug for customers to enter in My perks.</p></div>
        <strong className="rounded-xl bg-surface-secondary px-4 py-3 text-primary">{slug}</strong>
      </section>
      <section className="cx-card cx-stack">
        <h2>Discovery</h2>
        <form action={save} className="cx-form">
          <label><input type="checkbox" name="enabled" defaultChecked={program.discoverable} /> List this business and its current offers in My perks</label>
          <OptionalHint label="What can people see?">
            Signed-in consumers can see your business name, slug and available offers. Joining still requires explicit purchase-matching consent.
          </OptionalHint>
          <Submit value="discovery">Save discovery settings</Submit>
        </form>
      </section>
      <section className="cx-stack">
        <div className="cx-between">
          <h2>Offers</h2>
          <Panel tourTarget="rewards-offer" label={<><Plus size={18} /> New offer</>} title="Create an offer">
            <form action={save} className="cx-form">
              <label>Offer title<input name="title" required maxLength={200} /></label>
              <label>Point cost<input name="cost" type="number" min={0} max={1000000} required defaultValue={0} /></label>
              <p>Zero points makes this a free perk.</p>
              <div className="cx-pair">
                <label>Start date<input name="starts" type="date" required defaultValue={today} /></label>
                <label>End date<input name="ends" type="date" required min={today} /></label>
              </div>
              <label>Redemption limit<input name="capacity" type="number" required min={1} max={100000} /></label>
              <label><input name="purchase" type="checkbox" /> Require a confirmed purchase</label>
              <Submit value="offer">Create offer</Submit>
            </form>
          </Panel>
        </div>
        <Offers offers={offers} today={today} />
      </section>
      <section className="cx-card cx-stack">
        <h2>Recent points activity</h2>
        {activity.length === 0 && <p>No claims, referrals or redemptions yet.</p>}
        {activity.map(entry => <article key={entry.id} className="cx-row cx-between">
          <div><strong>{entry.kind}</strong><p>{shortDate(entry.date)}</p></div>
          <span>{entry.points > 0 && "+"}{entry.points} points</span>
        </article>)}
      </section>
    </>}
  </section>
}
