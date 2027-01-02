"use client"

import { useState } from "react"
import { Gift, Ticket, Sparkles } from "lucide-react"
import { Empty, Status } from "@/app/components/commercial/pieces"
import { shortDate } from "@/app/lib/money"

export type Offer = {
  id: string; title: string; cost: number; starts: string; ends: string
  capacity: number; used: number; purchase_required: boolean
}

export function Offers({ offers, today }: { offers: Offer[]; today: string }) {
  const [filter, setFilter] = useState("All")
  const shown = offers.filter(o => filter === "All" || (filter === "Free perks" ? o.cost === 0 : o.cost > 0))
  return <>
    <div className="cx-between">
      <div className="cx-toggle" role="group" aria-label="Offer type">
        {["All","Points","Free perks"].map(label => <button key={label} aria-pressed={label === filter}
          onClick={() => setFilter(label)}>{label}</button>)}
      </div>
      <p>{offers.reduce((sum, offer) => sum + offer.used, 0)} redemptions</p>
    </div>
    {!shown.length ? <div className="cx-card">
      <Empty icon={Ticket} title={offers.length ? "No offers in this category" : "Create your first offer"}>
        <p>Set a point cost for a reward, or use zero for a free perk.</p>
      </Empty>
    </div> : <div className="cx-grid">
      {shown.map(o => <article className="cx-tile cx-stack" key={o.id}>
        <div className="cx-between">
          <span className="cx-symbol">{o.cost ? <Sparkles size={21} /> : <Gift size={21} />}</span>
          <Status value={today < o.starts ? "scheduled" : today > o.ends ? "expired" : o.used >= o.capacity ? "full" : "active"} />
        </div>
        <div>
          <h3>{o.title}</h3>
          <strong className="text-primary">{o.cost ? o.cost.toLocaleString("en-US") + " points" : "Free perk"}</strong>
        </div>
        <p>{shortDate(o.starts)} – {shortDate(o.ends)}</p>
        <p>{o.purchase_required ? "Confirmed purchase required" : "Open to all members"}</p>
        <div>
          <div className="cx-between mb-2"><small>Redemptions</small><strong>{o.used} / {o.capacity}</strong></div>
          <div className="cx-meter"><span style={{width: o.used / o.capacity * 100 + "%"}} /></div>
        </div>
      </article>)}
    </div>}
  </>
}
