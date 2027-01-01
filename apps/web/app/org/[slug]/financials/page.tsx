import { redirect } from "next/navigation"
import { fields, formStyle, panel, session } from "@/app/lib/commercial"

type Row = { day: string; category: string; reference: string; kind: string; state: string; cents: string }
const columns = ["revenue","pending","projected","refunds","suppliers","fees","expenses","gross","net"] as const
type Month = Record<typeof columns[number],string> & { month: string }
type Report = { rows: Row[]; months: Month[] }

function dollars(cents: string) {
  const amount = BigInt(cents)
  const magnitude = amount < BigInt(0) ? -amount : amount
  return (amount < BigInt(0) ? "-$" : "$") + (magnitude / BigInt(100)).toLocaleString("en-US") + "." + String(magnitude % BigInt(100)).padStart(2,"0")
}

function csvCell(value: string) {
  const safe = /^[\s\u0000-\u001f]*[=+@-]/.test(value) ? "'" + value : value
  return '"' + safe.replaceAll('"','""') + '"'
}

export default async function Financials({ params, searchParams }: {
  params: Promise<{ slug: string }>
  searchParams: Promise<{ start?: string; end?: string; failed?: string }>
}) {
  const { slug } = await params
  const query = await searchParams
  const today = new Date().toISOString().slice(0,10)
  const start = query.start ?? today.slice(0,4) + "-01-01"
  const end = query.end ?? today.slice(0,4) + "-12-31"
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

  const rows = report?.rows ?? []
  const csv = ["Date,Reference,Category,Type,Status,USD cents", ...rows.map(row =>
    [row.day,row.reference,row.category,row.kind,row.state,row.cents].map(csvCell).join(","))].join("\r\n")
  return <main className="space-y-5">
    <h1 className="text-3xl font-semibold">Financials</h1>
    <p>Estimated operating results in USD. For internal planning only. Transfers and test payments are excluded.</p>
    <form className={formStyle}>
      <label>From<input className="block" type="date" required name="start" defaultValue={start} /></label>
      <label>Through<input className="block" type="date" required name="end" defaultValue={end} /></label>
      <button>Apply dates</button>
      {rows.length > 0 && <a className="underline" download="financials.csv" href={"data:text/csv;charset=utf-8," + encodeURIComponent(csv)}>Export CSV</a>}
    </form>
    {error || !report ? <p role="alert">Check workspace access and select a date range of up to one year.</p> : <>
      <section className="grid grid-cols-2 gap-3 md:grid-cols-3">
        {columns.map(key => <div key={key} className={panel}>
          <h2 className="capitalize">{key === "revenue" ? "Actual revenue" : key}</h2>
          <p className="break-words text-xl font-semibold">{dollars(String(report.months.reduce((sum,m) => sum + BigInt(m[key]),BigInt(0))))}</p>
        </div>)}
      </section>
      <section className={panel}>
        <h2 className="font-semibold">Add record</h2>
        {query.failed && <p role="alert">Check the amount, dates and unique reference. Only projected income can recur.</p>}
        <form action={record} className={formStyle}>
          <label>Date<input className="block" type="date" name="date" required defaultValue={today} /></label>
          <label>Type<select className="block" name="kind">
            {["income","commerce","expense","supplier","fee","refund","transfer"].map(k => <option key={k}>{k}</option>)}
          </select></label>
          <label>Status<select className="block" name="state"><option>actual</option><option>pending</option><option>projected</option></select></label>
          <label>Category<input className="block" name="category" required maxLength={100} /></label>
          <label>USD cents<input className="block" name="cents" type="number" min={1} max={9999999999} required /></label>
          <label>Unique reference<input className="block" name="reference" required maxLength={160} /></label>
          <label>Monthly projection through<input className="block" type="date" name="until" /></label>
          <button>Record</button>
        </form>
      </section>
      <section className={panel}>
        <h2 className="font-semibold">Monthly summary</h2>
        <div className="overflow-x-auto"><table className="w-full text-right [&_td]:p-2 [&_th]:p-2">
          <thead><tr><th>Month</th>{columns.map(k => <th key={k} className="capitalize">{k}</th>)}</tr></thead>
          <tbody>{report.months.map(m => <tr key={m.month}><td>{m.month}</td>{columns.map(k => <td key={k}>{dollars(m[k])}</td>)}</tr>)}</tbody>
        </table></div>
      </section>
      <section className={panel}>
        <h2 className="font-semibold">Transactions</h2>
        {!rows.length && <p>No transactions in this period.</p>}
        {rows.map(r => <div key={r.day + r.reference} className="flex flex-wrap justify-between gap-2 border-t border-border pt-2">
          <span className="break-all">{r.day} · {r.reference} · {r.category}</span>
          <span>{r.kind} · {r.state} · {dollars(r.cents)}</span>
        </div>)}
      </section>
    </>}
  </main>
}
