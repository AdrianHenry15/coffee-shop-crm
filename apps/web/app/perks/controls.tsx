"use client"

import { useState } from "react"
import { Camera, ImagePlus, Share2 } from "lucide-react"

export function Referral({ slug, code }: { slug: string; code: string }) {
  const [message, setMessage] = useState("")
  async function share() {
    const url = new URL("/perks", window.location.origin)
    url.searchParams.set("merchant", slug)
    url.searchParams.set("referral", code)
    try {
      if (navigator.share) {
        await navigator.share({ title: "Join me on Coffeeshop", url: url.href })
      } else {
        await navigator.clipboard.writeText(url.href)
        setMessage("Invitation link copied")
      }
    } catch (error) {
      if (!(error instanceof Error && error.name === "AbortError")) setMessage("Share the merchant slug and code below.")
    }
  }
  return <div className="cx-stack">
    <button type="button" className="cx-button secondary" onClick={share}><Share2 size={17} /> Share referral</button>
    {message && <p role="status">{message}</p>}
    <div>
      <p>Merchant slug</p><strong>{slug}</strong>
      <p className="mt-3">Referral code</p><code className="text-sm">{code}</code>
    </div>
  </div>
}

export function ReceiptImage() {
  const [capture, setCapture] = useState(false)
  const [name, setName] = useState("")
  return <div className="cx-stack">
    <div className="cx-toggle" role="group" aria-label="Image source">
      <button type="button" aria-pressed={!capture} onClick={() => setCapture(false)}><ImagePlus size={17} /> Choose file</button>
      <button type="button" aria-pressed={capture} onClick={() => setCapture(true)}><Camera size={17} /> Camera</button>
    </div>
    <label className="cx-receipt-picker">
      <input name="image" type="file" required accept="image/jpeg,image/png,image/webp"
        capture={capture ? "environment" : undefined} onChange={event => setName(event.target.files?.[0]?.name ?? "")} />
      {capture ? <Camera size={26} /> : <ImagePlus size={26} />}
      <span>{name || (capture ? "Photograph receipt" : "Choose receipt image")}</span>
      <small>JPEG, PNG or WebP · Up to 4 MB</small>
    </label>
  </div>
}
