import { redirect } from "next/navigation"
import { ArrowDownLeft, ArrowUpRight, CalendarDays, Plus, TrendingUp } from "lucide-react"
import { OptionalHint } from "@/app/components/crm/optional-hint"
import { Panel, Submit } from "@/app/components/commercial/panel"
import { fields, session } from "@/app/lib/commercial"
import { dollars, shortDate } from "@/app/lib/money"
import { ReportDetails, type Report } from "./report"

type Query = { start?: string; end?: string; year?: string; month?: string; failed?: string }

function dates(query: Query, today: string) {
  if (query.month && /^\d{4}-(0[1-9]|1[0-2])$/.test(query.month)) {
    const [year, month] = query.month.split("-").map(Number)
    return { start: query.month + "-01", end: new Date(Date.UTC(year, month, 0)).toISOString().slice(0,10) }
  }
  const year = query.year && /^\d{4}$/.test(query.year) ? query.year : today.slice(0,4)
  return { start: query.start ?? year + "-01-01", end: query.end ?? year + "-12-31" }
}

function DateFilters({ start, end }: { start: string; end: string }) {
  return <div className="cx-between">
    <div className="cx-actions">
      <CalendarDays size={18} className="text-primary" />
      <strong>{shortDate(start)} – {shortDate(end)}</strong>
    </div>
    <Panel tourTarget="financial-period" title="Reporting period" secondary label="Change period">
      <form className="cx-form">
        <label>Month<input name="month" type="month" required defaultValue={start.slice(0,7)} /></label>
        <button className="cx-button">View month</button>
      </form>
      <form className="cx-form">
        <label>Year<input name="year" type="number" required min={1000} max={9999} defaultValue={start.slice(0,4)} /></label>
        <button className="cx-button">View year</button>
      </form>
      <form className="cx-form">
        <div className="cx-pair">
          <label>From<input name="start" type="date" required defaultValue={start} /></label>
          <label>Through<input name="end" type="date" required defaultValue={end} /></label>
        </div>
        <button className="cx-button">Apply custom range</button>
      </form>
    </Panel>
  </div>
}

export default async function Financials({ params, searchParams }: {
  params: Promise<{ slug: string }>
  searchParams: Promise<Query>
}) {
  const { slug } = await params
  const query = await searchParams
  const today = new Date().toISOString().slice(0,10)
  const { start, end } = dates(query, today)
  const client = await session()
  const { data, error } = await client.rpc("financial_report", { p_slug: slug, p_start: start, p_end: end })
  const report = data as unknown as Report | null

  async function record(form: FormData) {
    "use server"
    const client = await session()
    const { error } = await client.rpc("financial_record", { p_slug: slug, p_data: fields(form) })
    const range = new URLSearchParams({ start, end })
    if (error) range.set("failed","1")
    redirect("/org/" + slug + "/financials?" + range)
  }

  if (error || !report) return <section className="cx">
    <h1>Financials</h1><p role="alert" className="cx-alert">Check workspace access and select a date range of up to one year.</p>
    <a className="cx-link" href={"/org/" + slug + "/financials"}>Reset dates</a>
  </section>

  const total = (key: keyof Report["months"][number]) => report.months.reduce((sum,m) => sum + BigInt(m[key]),BigInt(0))
  const expense = total("expenses") + total("fees") + total("suppliers")
  const summaries = [
    { title: "Estimated profit", value: total("net"), detail: "Gross profit " + dollars(total("gross")), icon: TrendingUp },
    { title: "Actual expenses", value: expense, detail: "Includes suppliers and fees", icon: ArrowDownLeft },
    { title: "Projected income", value: total("projected"), detail: dollars(total("projected_costs")) + " projected expenses", icon: CalendarDays },
  ]
  return <section className="cx">
    <header className="cx-between">
      <h1>Financials</h1>
      <Panel tourTarget="financial-record" label={<><Plus size={18} /> Add transaction</>} title="Add transaction">
        <form action={record} className="cx-form">
          <label>Amount (USD)<input name="amount" type="number" inputMode="decimal" min="0.01" max="99999999.99" step="0.01" required placeholder="0.00" /></label>
          <label>Transaction date<input name="date" type="date" required defaultValue={today} /></label>
          <div className="cx-pair">
            <label>Type<select name="kind">
              {["income","commerce","expense","supplier","fee","refund","transfer"].map(k => <option key={k}>{k}</option>)}
            </select></label>
            <label>Status<select name="state"><option>actual</option><option>pending</option><option>projected</option></select></label>
          </div>
          <label>Category<input name="category" required maxLength={100} placeholder="e.g. Rent" /></label>
          <label>Unique reference<input name="reference" required maxLength={160} placeholder="Invoice or receipt number" /></label>
          <label>Repeat monthly through<input name="until" type="date" /></label>
          <p>Projected income and expenses can repeat for up to five years. Leave the end date blank for a single entry.</p>
          <Submit value="record">Save transaction</Submit>
        </form>
      </Panel>
    </header>
    {query.failed && <p role="alert" className="cx-alert">Check the amount, dates and unique reference. Use projected income or expense for monthly entries.</p>}
    <DateFilters start={start} end={end} />
    <div data-tour="financial-results" className="cx-metrics">
      <article className="cx-card cx-hero cx-stack">
        <div className="cx-between"><h3>Actual revenue</h3><ArrowUpRight size={21} /></div>
        <strong className="cx-value">{dollars(total("revenue"))}</strong>
        <p>{dollars(total("pending"))} pending</p>
      </article>
      {summaries.map(({ title, value, detail, icon: Icon }) => <article key={title} className="cx-card cx-stack">
        <div className="cx-between"><h3>{title}</h3><Icon size={20} className="text-primary" /></div>
        <strong className="cx-value">{dollars(value)}</strong>
        <p>{detail}</p>
      </article>)}
    </div>
    <OptionalHint label="Where these figures come from">
      Verified Commerce payments, refunds, processing fees and supplier costs appear as test entries. Live paid Website Manager invoices count as actual income,
      and live open invoices count as pending. Other verified transactions can be entered manually.
    </OptionalHint>
    <ReportDetails key={start + end} report={report} />
    <p>Operating estimates in USD. Profit subtracts refunds, supplier costs, fees and expenses. Transfers and test payments are excluded.</p>
  </section>
}
