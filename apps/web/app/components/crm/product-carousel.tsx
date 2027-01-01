"use client"

import { useRef, useState, type ReactNode } from "react"
import { ArrowLeft, ArrowRight, Grid2X2, Rows3 } from "lucide-react"

type Item = {
  id: string
  name: string
  status: string
  card: ReactNode
  details?: ReactNode
}

export function ProductCarousel({ items }: { items: Item[] }) {
  const track = useRef<HTMLDivElement>(null)
  const dialog = useRef<HTMLDialogElement>(null)
  const [selected, select] = useState<string>()
  const [grid, setGrid] = useState(false)
  const [query, setQuery] = useState("")
  const [status, setStatus] = useState("")
  const [sort, setSort] = useState("")
  const shown = items.filter(item =>
    (!status || status === item.status) &&
    item.name.toLowerCase().includes(query.trim().toLowerCase())
  )
  if (sort) shown.sort((a,b) => a.name.localeCompare(b.name) * (sort === "asc" ? 1 : -1))
  const current = items.find(item => item.id === selected)

  function move(direction: number) {
    const node = track.current
    if (!node?.firstElementChild) return
    const step = node.firstElementChild.getBoundingClientRect().width + parseFloat(getComputedStyle(node).gap)
    node.scrollBy({ left: direction * step })
  }

  return (
    <section className="space-y-4">
      <div className="merch-toolbar flex flex-wrap items-center gap-2">
        <input type="search" aria-label="Search products" placeholder="Search products"
          className="min-w-0 flex-1 rounded-xl border border-border bg-surface px-4"
          value={query} onChange={event => setQuery(event.target.value)} />
        <select aria-label="Filter by status" className="border border-border bg-surface px-3 capitalize"
          value={status} onChange={event => setStatus(event.target.value)}>
          <option value="">All statuses</option>
          {[...new Set(items.map(item => item.status))].map(value => <option key={value}>{value}</option>)}
        </select>
        <select aria-label="Sort products" className="border border-border bg-surface px-3"
          value={sort} onChange={event => setSort(event.target.value)}>
          <option value="">Default order</option>
          <option value="asc">Name A–Z</option>
          <option value="desc">Name Z–A</option>
        </select>
        <button className="browse-button" aria-label={grid ? "Show carousel" : "Show grid"} onClick={() => setGrid(!grid)}>
          {grid ? <Rows3 /> : <Grid2X2 />}
        </button>
        {!grid && <>
          <button className="browse-button" aria-label="Previous product" onClick={() => move(-1)}><ArrowLeft /></button>
          <button className="browse-button" aria-label="Next product" onClick={() => move(1)}><ArrowRight /></button>
        </>}
      </div>
      <div ref={track} className={grid ? "merch-grid" : "merch-track"} role="region" aria-label="Products" tabIndex={0}
        onKeyDown={event => {
          if (grid || event.target !== event.currentTarget) return
          if (event.key === "ArrowLeft" || event.key === "ArrowRight") {
            event.preventDefault()
            move(event.key === "ArrowLeft" ? -1 : 1)
          }
        }}>
        {shown.map(item => (
          <article key={item.id} className="merch-card">
            {item.card}
            {item.details && <button className="mx-5 mb-5 rounded-xl bg-primary p-3 text-primary-foreground"
              onClick={() => { select(item.id); dialog.current?.showModal() }}>
              Manage variants
            </button>}
          </article>
        ))}
      </div>
      {!shown.length && <p role="status" className="py-8 text-center text-muted">No matching products</p>}
      <dialog ref={dialog} aria-label="Product variants" className="m-auto max-h-[85dvh] w-[min(92vw,860px)] rounded-2xl bg-surface p-6 text-foreground backdrop:bg-black/50">
        <div className="mb-5 flex items-center justify-between gap-4">
          <h2>{current?.name}</h2>
          <button className="browse-button" onClick={() => dialog.current?.close()}>Close</button>
        </div>
        {current?.details}
      </dialog>
    </section>
  )
}
