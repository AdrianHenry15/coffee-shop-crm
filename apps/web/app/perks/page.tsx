import { createHash, randomUUID } from "node:crypto"
import { manualExtraction } from "@/app/lib/receipt-extraction"
import Link from "next/link"
import { redirect } from "next/navigation"
import { Camera, ChevronRight, Coffee, Gift, Plus, ReceiptText, Sparkles, UserRound, Wallet } from "lucide-react"
import { HelpLauncher } from "@/app/components/crm/first-run-tour"
import { HintPreferences, OptionalHint } from "@/app/components/crm/optional-hint"
import { WorkspaceWalkthrough } from "@/app/components/crm/workspace-walkthrough"
import { createClient } from "@/app/lib/supabase/server"
import { Panel, Submit } from "@/app/components/commercial/panel"
import { Empty, Status } from "@/app/components/commercial/pieces"
import { ThemeSwitcher } from "@/app/components/crm/theme-switcher"
import { fields, session } from "@/app/lib/commercial"
import { dollars, shortDate } from "@/app/lib/money"
import { ReceiptImage, Referral } from "./controls"

type DiscoveredMerchant = {
  slug: string
  name: string
  offers: { id: string; title: string; cost: number; ends: string; purchase_required: boolean }[]
}

type Receipt = { id: string; merchant: string; purchased: string; cents: number }
type Portal = {
  name: string | null
  receipts: Receipt[]
  programs: {
    slug: string; name: string; code: string; balance: number
    offers: { id: string; title: string; cost: number; ends: string; purchase_required: boolean }[]
    orders: { id: string; date: string; total: number; status: "confirmed" | "cancelled" | "partially_refunded" | "refunded"; claimed: boolean;
      refunded: number; shipping: string | null; carrier: string | null; tracking: string | null }[]
    history: { title: string; date: string; expires: string | null; points: number; kind: "credit" | "redemption" | "reversal" }[]
  }[]
}

async function save(form: FormData) {
  "use server"
  const client = await session()
  const values = fields(form)
  const views: Record<string,string> = { profile: "profile", receipt: "receipts", correct: "receipts", redeem: "offers" }
  const view = views[values.operation] ?? "wallet"
  const destination = "/perks?view=" + view
  if (values.operation === "earn" && !testPurchaseRewardsEnabled()) redirect(destination + "&failed=1")
  let path: string | undefined
  const bucket = client.storage.from("consumer-receipts")
  if (values.operation === "receipt") {
    const { data } = await client.auth.getUser()
    const file = form.get("image")
    if (!data.user || !(file instanceof File) || file.size > 4194304 || !file.size) redirect(destination + "&failed=1")
    const bytes = Buffer.from(await file.arrayBuffer())
    const valid = (file.type === "image/png" && bytes.subarray(0,8).toString("hex") === "89504e470d0a1a0a")
      || (file.type === "image/jpeg" && bytes.subarray(0,3).toString("hex") === "ffd8ff")
      || (file.type === "image/webp" && bytes.toString("ascii",0,4) === "RIFF" && bytes.toString("ascii",8,12) === "WEBP")
    if (!valid) redirect(destination + "&failed=1")
    const extracted = await manualExtraction(bytes, file.type)
    values.merchant ||= extracted.merchant ?? ""
    values.date ||= extracted.date ?? ""
    values.cents ||= String(extracted.cents ?? "")
    values.id = randomUUID()
    values.digest = createHash("sha256").update(bytes).digest("hex")
    path = data.user.id + "/" + values.id
    const { error } = await bucket.upload(path, bytes, { contentType: file.type })
    if (error) redirect(destination + "&failed=1")
  }
  const { error } = await client.rpc("consumer_portal", { p_action: values.operation, p_data: values })
  if (error && path && error.code) await bucket.remove([path])
  redirect(destination + (error ? "&failed=1" : ""))
}

function ReceiptForm({ receipt }: { receipt?: Receipt }) {
  return <form action={save} className="cx-form">
    {receipt ? <input type="hidden" name="id" value={receipt.id} /> : <ReceiptImage />}
    <label>Merchant<input className="block" name="merchant" required defaultValue={receipt?.merchant} /></label>
    <label>Date<input className="block" type="date" name="date" required defaultValue={receipt?.purchased} /></label>
    <label>Amount (USD)<input type="number" name="amount" inputMode="decimal" step=".01" min=".01" max="999999.99" required defaultValue={receipt ? (receipt.cents / 100).toFixed(2) : ""} /></label>
    <p>Enter the details from your receipt. Uploads do not earn points.</p>
    <Submit value={receipt ? "correct" : "receipt"}>{receipt ? "Save correction" : "Save receipt"}</Submit>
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

const testPurchaseRewardsEnabled = () => process.env.COMMERCE_TEST_PURCHASE_REWARDS_ENABLED === "true"

type Merchant = Portal["programs"][number]
const navigation = [
  { key: "wallet", label: "Wallet", icon: Wallet },
  { key: "offers", label: "Offers", icon: Gift },
  { key: "receipts", label: "Receipts", icon: ReceiptText },
  { key: "profile", label: "Profile", icon: UserRound },
]

function Join({ merchant, referral }: { merchant?: string; referral?: string }) {
  return <Panel tourTarget="perks-join" label={<><Plus size={17} /> Join a business</>} title="Join a rewards program">
    <p>Enter the merchant slug shared by the business or a friend.</p>
    <form action={save} className="cx-form">
      <label>Merchant slug<input required name="slug" defaultValue={merchant} /></label>
      <label>Referral code (optional)<input name="referral" defaultValue={referral} /></label>
      <label><input type="checkbox" required name="consent" /> I agree to match my confirmed purchases at this business using my verified email.</label>
      <Submit value="join">Join program</Submit>
    </form>
  </Panel>
}

function MerchantCard({ merchant }: { merchant: Merchant }) {
  return <article className="cx-hero cx-card cx-wallet-card cx-stack">
    <div className="cx-between"><h2>{merchant.name}</h2><Sparkles size={21} /></div>
    <div><strong className="cx-value large">{merchant.balance.toLocaleString("en-US")}</strong> <span>points</span></div>
    <div className="cx-between">
      <p>{merchant.offers.length} {merchant.offers.length === 1 ? "offer" : "offers"}</p>
      <Panel secondary label={<>View details <ChevronRight size={17} /></>} title={merchant.name}>
        <Referral slug={merchant.slug} code={merchant.code} />
        <h3>Test purchase history</h3>
        {!merchant.orders.length && <p>No matched test purchases yet.</p>}
        {merchant.orders.map(order => <form key={order.id} action={save} className="cx-form cx-row">
          <input type="hidden" name="slug" value={merchant.slug} /><input type="hidden" name="id" value={order.id} />
          <div className="cx-between"><span>{shortDate(order.date)}</span><strong>{dollars(order.total)}</strong></div>
          {order.refunded > 0 && <p>Refunded {dollars(order.refunded)}</p>}
          {order.shipping && <p className="capitalize">{order.shipping} · {order.carrier} {order.tracking}</p>}
          {order.status === "cancelled" && <Status value="Checkout expired" />}
          {order.status === "refunded" && <Status value="Fully refunded" />}
          {(order.status === "confirmed" || order.status === "partially_refunded") && <>
            <Downloads order={order.id} />
            {order.claimed ? <Status value="Points claimed" /> : testPurchaseRewardsEnabled() && <Submit value="earn">Claim points</Submit>}
          </>}
        </form>)}
        <h3>Points & redemptions</h3>
        {!merchant.history.length && <p>Your points and redeemed offers will appear here.</p>}
        {merchant.history.map((entry,index) => <div key={index} className="cx-row cx-between">
          <div><strong>{entry.title}</strong><p>{shortDate(entry.date)}</p>
            {entry.expires && <p>Expires {shortDate(entry.expires)}</p>}
          </div>
          <span>{entry.points > 0 && "+"}{entry.points} points</span>
        </div>)}
        <form action={save} className="cx-form">
          <input type="hidden" name="slug" value={merchant.slug} />
          <p>Withdrawing consent ends purchase matching and hides this program from your wallet.</p>
          <Submit value="leave">Withdraw consent</Submit>
        </form>
      </Panel>
    </div>
  </article>
}

function Offers({ programs }: { programs: Merchant[] }) {
  const available = programs.flatMap(merchant => merchant.offers.map(offer => ({ merchant, offer })))
  return <>
    <h1 data-tour="perks-offers">Available offers</h1>
    {!available.length ? <div className="cx-card"><Empty icon={Gift} title="No offers right now">
      <p>{programs.length ? "New offers from your businesses will appear here." : "Join a business to see its perks and rewards."}</p>
    </Empty></div> : <div className="cx-grid">
      {available.map(({ merchant, offer }) => {
        const purchaseUnavailable = offer.purchase_required && !testPurchaseRewardsEnabled()
        const needsPurchase = offer.purchase_required && !merchant.orders.some(order => (order.status === "confirmed" || order.status === "partially_refunded"))
        const missing = offer.cost - merchant.balance
        return <form action={save} key={offer.id} className="cx-tile cx-stack">
          <input type="hidden" name="slug" value={merchant.slug} /><input type="hidden" name="id" value={offer.id} />
          <div className="cx-between"><span className="cx-symbol"><Gift size={20} /></span>
            {offer.cost ? <strong>{offer.cost} points</strong> : <Status value="Free" />}
          </div>
          <div><p>{merchant.name}</p><h3>{offer.title}</h3></div>
          <p>Through {shortDate(offer.ends)}{offer.purchase_required && " · Purchase required"}</p>
          {purchaseUnavailable ? <p>Purchase rewards are currently unavailable.</p> : needsPurchase ? <p>Requires a confirmed purchase</p> : missing > 0 ? <p>{missing} more points needed</p> : <Submit value="redeem">Redeem offer</Submit>}
        </form>
      })}
    </div>}
    <section className="cx-card cx-stack">
      <h2>Redemption history</h2>
      {programs.flatMap(merchant => merchant.history.filter(entry => entry.kind === "redemption")
        .map(entry => ({...entry, merchant: merchant.name}))).sort((a,b) => b.date.localeCompare(a.date))
        .map((entry,index) => <article key={index} className="cx-row cx-between">
          <div><h3>{entry.title}</h3><p>{entry.merchant} · {shortDate(entry.date)}</p></div>
          <strong>{entry.points ? -entry.points + " points" : "Free perk"}</strong>
        </article>)}
      {!programs.some(p => p.history.some(h => h.kind === "redemption")) && <p>No redemptions yet.</p>}
    </section>
  </>
}

async function Discovery({ after }: { after: string }) {
  const client = await session()
  const { data, error } = await client.rpc("consumer_discover_perks", { p_after: after })
  if (error || !Array.isArray(data)) return <p role="alert">Unable to load participating businesses.</p>
  const results = data as unknown as DiscoveredMerchant[]
  const merchants = results.slice(0, 20)
  return <section className="cx-card cx-stack">
    <h2>Discover businesses</h2>
    {merchants.length === 0 && <p>No participating businesses on this page.</p>}
    {merchants.map(merchant => <article className="cx-row cx-stack" key={merchant.slug}>
      <div className="cx-between">
        <h3>{merchant.name}</h3>
        <Link className="cx-link" href={"/perks?" + new URLSearchParams({ merchant: merchant.slug })}>View join invitation</Link>
      </div>
      {merchant.offers.map(offer => <p key={offer.id}>
        {offer.title} · {offer.cost ? offer.cost + " points" : "Free"} · Through {shortDate(offer.ends)}
        {offer.purchase_required && " · Purchase required"}
      </p>)}
    </article>)}
    <div className="cx-actions">
      {after && <Link className="cx-link" href="/perks?view=offers">First page</Link>}
      {results.length > 20 && <Link className="cx-link" href={"/perks?" + new URLSearchParams({
        view: "offers", after: merchants[19].slug,
      })}>Next page</Link>}
    </div>
  </section>
}

function Receipts({ receipts }: { receipts: Receipt[] }) {
  const month = new Date().toISOString().slice(0,7)
  const total = (items: Receipt[]) => items.reduce((sum, item) => sum + BigInt(item.cents), BigInt(0))
  return <>
    <header className="cx-between"><h1>Receipts</h1>
      <Panel tourTarget="perks-receipt" title="Add receipt" label={<><Camera size={18} /> Add receipt</>}><ReceiptForm /></Panel>
    </header>
    <p className="text-sm text-muted">Receipt uploads are for your records and do not earn points.</p>
    <div className="cx-card cx-hero cx-pair">
      <div><p>This month</p><strong className="cx-value">{dollars(total(receipts.filter(r => r.purchased.startsWith(month))))}</strong></div>
      <div><p>All receipts</p><strong className="cx-value">{dollars(total(receipts))}</strong></div>
    </div>
    <section className="cx-card cx-stack">
      <h2>Receipt history</h2>
      {!receipts.length && <Empty icon={ReceiptText} title="Save your first receipt">
        <p>Take a photo or choose an image, then confirm the purchase details. Receipts do not earn points.</p>
      </Empty>}
      {receipts.map(r => <article key={r.id} className="cx-row cx-between">
        <div><h3>{r.merchant}</h3><p>{shortDate(r.purchased)}</p></div>
        <div className="cx-actions">
          <strong>{dollars(r.cents)}</strong>
          <Panel title="Receipt details" label="View" secondary>
            <a className="cx-link" href={"/perks/receipt/" + r.id}>View image</a>
            <ReceiptForm receipt={r} />
          </Panel>
        </div>
      </article>)}
    </section>
  </>
}

export default async function Perks({ searchParams }: {
  searchParams: Promise<{ failed?: string; view?: string; merchant?: string; referral?: string; after?: string }>
}) {
  const client = await createClient()
  const { data: auth } = await client.auth.getUser()
  if (!auth.user) redirect("/login")
  const { data, error } = await client.rpc("consumer_portal", { p_action: "read", p_data: {} })
  if (error || !data) return <p role="alert">Unable to load your perks.</p>
  const portal = data as unknown as Portal
  const query = await searchParams
  const view = navigation.find(item => item.key === query.view)?.key ?? "wallet"
  const join = <Join merchant={query.merchant} referral={query.referral} />
  return <HintPreferences userId={auth.user.id}>
    <main className="cx cx-perks">
    <header className="cx-between">
      <Link href="/dashboard" className="cx-wordmark"><Coffee size={25} />Coffeeshop</Link>
      <nav aria-label="My perks" className="cx-tabs">
        {navigation.map(({ key, label, icon: Icon }) => <Link key={key} href={"/perks?view=" + key}
          aria-current={view === key ? "page" : undefined}><Icon size={20} />{label}</Link>)}
      </nav>
      <HelpLauncher />
    </header>
    {query.failed && <p role="alert" className="cx-alert">Unable to save. Check your eligibility, the details entered and whether this receipt already exists.</p>}
    {view === "wallet" && <>
      <div className="cx-between"><h1 data-tour="perks-wallet">My perks</h1>{portal.programs.length > 0 && !query.merchant && join}</div>
      {query.merchant && portal.programs.length > 0 && <div className="cx-card cx-between"><p>Invitation from {query.merchant}</p>{join}</div>}
      {portal.programs.length > 0 ? <div className="cx-grid cx-wallet">
        {portal.programs.map(p => <MerchantCard key={p.slug} merchant={p} />)}
      </div> : <section className="cx-card cx-hero cx-welcome">
        <span className="cx-symbol"><Wallet size={24} /></span>
        <h2>{query.merchant ? "Join " + query.merchant : "Your rewards wallet"}</h2>
        <p>Join a participating business to see your balance and discover its offers.</p>
        {join}
      </section>}
      {testPurchaseRewardsEnabled() ? <OptionalHint label="Which purchases can earn points?">
        Join the merchant and consent to matching confirmed test purchases to your verified email. Claim eligible
        purchases from the merchant’s Wallet details. Refunds reduce the points earned. Receipt uploads do not earn points.
      </OptionalHint> : <p>Purchase rewards are currently unavailable. You can still browse offers and save receipts.</p>}
      <div className="cx-pair cx-wallet-links">
        <Link className="cx-tile cx-between" href="/perks?view=offers">
          <span className="cx-symbol"><Gift size={22} /></span>
          <div><h3>Offers</h3><p>{portal.programs.reduce((sum,p) => sum + p.offers.length,0)} available</p></div><ChevronRight size={18} />
        </Link>
        <Link className="cx-tile cx-between" href="/perks?view=receipts">
          <span className="cx-symbol"><ReceiptText size={22} /></span>
          <div><h3>Receipts</h3><p>{portal.receipts.length} saved</p></div><ChevronRight size={18} />
        </Link>
      </div>
    </>}
    {view === "offers" && <>
      <Offers programs={portal.programs} />
      <Discovery after={typeof query.after === "string" ? query.after.slice(0, 120) : ""} />
    </>}
    {view === "receipts" && <Receipts receipts={portal.receipts} />}
    {view === "profile" && <>
      <h1>Profile</h1>
      <section className="cx-card cx-stack">
        <form action={save} className="cx-form">
          <label>Display name<input data-tour="perks-profile" required name="name" maxLength={100} defaultValue={portal.name ?? ""} /></label>
          <Submit value="profile">Save profile</Submit>
        </form>
        <div className="cx-appearance"><ThemeSwitcher /></div>
        <Link href="/account" className="cx-link">Account settings</Link>
      </section>
    </>}
    </main>
    <WorkspaceWalkthrough key={auth.user.id} userId={auth.user.id} view={view} />
  </HintPreferences>
}
