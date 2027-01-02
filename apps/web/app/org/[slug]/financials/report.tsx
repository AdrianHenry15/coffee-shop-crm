"use client"

import { useState } from "react"
import { ChartNoAxesCombined, Download, ListFilter, Search, Wallet } from "lucide-react"
import { Empty, Status } from "@/app/components/commercial/pieces"
import { dollars, shortDate } from "@/app/lib/money"

export type Row = { day: string; category: string; reference: string; kind: string; state: string; cents: string }
export const columns = ["revenue","pending","projected","projected_costs","refunds","suppliers","fees","expenses","gross","net"] as const
export type Month = Record<typeof columns[number], string> & { month: string }
export type Report = { rows: Row[]; months: Month[] }

function csvCell(value: string) {
  const safe = /^[\s\u0000-\u001f]*[=+@-]/.test(value) ? "'" + value : value
  return '"' + safe.replaceAll('"','""') + '"'
}

const outflows = ["expense", "supplier", "fee"]
const monthLabel = (month: string) => new Date(month + "-01T00:00:00Z")
  .toLocaleDateString("en-US", { timeZone: "UTC", month: "short", year: "numeric" })
const percent = (value: bigint, max: bigint) => max ? Number(value * BigInt(10000) / max) / 100 : 0

function Performance({ months, rows }: Report) {
  const [selection, select] = useState("")
  const [comparison, setComparison] = useState("expenses")
  const timeline = [...months].reverse()
  const current = timeline.find(m => m.month === selection)
  const series = timeline.map(m => ({
    month: m.month,
    revenue: BigInt(m.revenue),
    secondary: comparison === "expenses" ? BigInt(m.expenses) + BigInt(m.fees) + BigInt(m.suppliers) : BigInt(m.projected),
  }))
  const max = series.reduce((peak, item) => [peak, item.revenue, item.secondary].reduce((a,b) => a > b ? a : b), BigInt(0))
  const categories = new Map<string, bigint>()
  for (const row of rows) {
    if (row.state !== "actual" || !outflows.includes(row.kind) || (current && !row.day.startsWith(current.month))) continue
    categories.set(row.category, (categories.get(row.category) ?? BigInt(0)) + BigInt(row.cents))
  }
  const ranked = Array.from(categories).sort((a,b) => a[1] > b[1] ? -1 : a[1] < b[1] ? 1 : 0)
  const total = ranked.reduce((sum, entry) => sum + entry[1], BigInt(0))

  return <div className="cx-performance">
    <section className="cx-card cx-stack">
      <div className="cx-between">
        <h2>Revenue trends</h2>
        <div className="cx-toggle" role="group" aria-label="Compare revenue with">
          <button aria-pressed={comparison === "expenses"} onClick={() => setComparison("expenses")}>Expenses</button>
          <button aria-pressed={comparison === "projected"} onClick={() => setComparison("projected")}>Projected</button>
        </div>
      </div>
      <div className="cx-actions cx-legend"><span>Actual revenue</span><span>{comparison === "expenses" ? "Actual expenses" : "Projected income"}</span></div>
      {max > BigInt(0) ? <>
        <div className="cx-chart">
          {series.map(item => {
            const label = monthLabel(item.month)
            const description = label + ", revenue " + dollars(item.revenue) + ", " + comparison + " " + dollars(item.secondary)
            return <button key={item.month} aria-pressed={item.month === selection} title={description} aria-label={description}
              onClick={() => select(selection === item.month ? "" : item.month)}>
              <span className="cx-bars">
                <i style={{height: percent(item.revenue, max) + "%"}} />
                <i style={{height: percent(item.secondary, max) + "%"}} />
              </span>
              <small>{label.slice(0,3)}</small>
            </button>
          })}
        </div>
        <div className="cx-between" aria-live="polite">
          {current ? <>
            <strong>{monthLabel(current.month)}</strong>
            <span>{dollars(current.revenue)} / {dollars(series.find(item => item.month === current.month)!.secondary)}</span>
            <button className="cx-link" onClick={() => select("")}>Full period</button>
          </> : <p>Select a month to explore its results.</p>}
        </div>
      </> : <Empty icon={ChartNoAxesCombined} title="No activity to chart">
        <p>Revenue and {comparison === "expenses" ? "expenses" : "income projections"} will appear here for this period.</p>
      </Empty>}
    </section>
    <section className="cx-card cx-stack">
      <div className="cx-between"><h2>Expenses by category</h2><small>{current ? monthLabel(current.month) : "Full period"}</small></div>
      <strong className="cx-value">{dollars(total)}</strong>
      {ranked.length ? <div className="cx-categories cx-stack">
        {ranked.map(([category, cents]) => <div key={category}>
          <div className="cx-between mb-2"><span>{category}</span><strong>{dollars(cents)}</strong></div>
          <div className="cx-meter"><span style={{ width: percent(cents,total) + "%" }} /></div>
        </div>)}
      </div> : <Empty icon={Wallet} title="No expenses recorded"><p>Actual costs, fees and expenses are grouped by category.</p></Empty>}
    </section>
  </div>
}

function Transactions({ rows }: { rows: Row[] }) {
  const [query, search] = useState("")
  const [status, setStatus] = useState("")
  const [type, setType] = useState("")
  const [category, setCategory] = useState("")
  const visible = rows.filter(row => (!status || row.state === status) && (!type || row.kind === type)
    && (!category || category === row.category)
    && [row.category,row.reference,row.day].some(field => field.toLowerCase().includes(query.trim().toLowerCase())))
  function exportRows() {
    const csv = ["Date,Reference,Category,Type,Status,USD cents", ...visible.map(row =>
      [row.day,row.reference,row.category,row.kind,row.state,row.cents].map(csvCell).join(","))].join("\r\n")
    const url = URL.createObjectURL(new Blob([csv], { type: "text/csv;charset=utf-8" }))
    const link = document.createElement("a")
    link.href = url
    link.download = "financials.csv"
    link.click()
    setTimeout(() => URL.revokeObjectURL(url), 1000)
  }
  return <section data-tour="financial-transactions" className="cx-card cx-stack">
    <div className="cx-between">
      <h2>Transactions <span className="text-sm font-normal text-muted">{visible.length}</span></h2>
      {visible.length > 0 && <button data-tour="financial-export" className="cx-button secondary" onClick={exportRows}><Download size={16} /> Export CSV</button>}
    </div>
    {rows.length > 0 && <div className="cx-filter">
      <label className="cx-search"><Search size={17} /><input type="search" aria-label="Search transactions" placeholder="Search reference or category" value={query} onChange={event => search(event.target.value)} /></label>
      <select aria-label="Filter by status" value={status} onChange={event => setStatus(event.target.value)}>
        <option value="">All statuses</option>
        {["actual","pending","projected","test"].map(item => <option key={item} value={item}>{item}</option>)}
      </select>
      <select aria-label="Filter by type" value={type} onChange={event => setType(event.target.value)}>
        <option value="">All types</option>
        {[...new Set(rows.map(row => row.kind))].sort().map(item => <option key={item}>{item}</option>)}
      </select>
      <select aria-label="Filter by category" value={category} onChange={event => setCategory(event.target.value)}>
        <option value="">All categories</option>
        {[...new Set(rows.map(row => row.category))].sort().map(item => <option key={item}>{item}</option>)}
      </select>
    </div>}
    {visible.length ? <div>
      {visible.map(row => <article key={row.day + row.reference} className="cx-row cx-transaction">
        <div><strong>{row.category}</strong><p>{row.reference}</p></div>
        <span>{shortDate(row.day)}</span>
        <span className="capitalize">{row.kind}</span>
        <Status value={row.state} />
        <strong>{dollars(row.cents)}</strong>
      </article>)}
    </div> : <Empty icon={ListFilter} title={rows.length ? "No matching transactions" : "No transactions yet"}>
      <p>{rows.length ? "Try a different search or filter." : "Add a transaction or choose a different reporting period."}</p>
    </Empty>}
  </section>
}

export function ReportDetails({ report }: { report: Report }) {
  return <>
    <Performance {...report} />
    <Transactions rows={report.rows} />
    {report.months.length > 0 && <details className="cx-card">
      <summary className="cursor-pointer font-semibold">Monthly summary</summary>
      <div className="overflow-x-auto"><table className="w-full text-right [&_td]:p-3 [&_th]:p-3">
        <thead><tr><th>Month</th>{columns.map(k => <th key={k} className="capitalize">{k.replaceAll("_", " ")}</th>)}</tr></thead>
        <tbody>{report.months.map(m => <tr key={m.month}><td>{m.month}</td>{columns.map(k => <td key={k}>{dollars(m[k])}</td>)}</tr>)}</tbody>
      </table></div>
    </details>}
  </>
}
