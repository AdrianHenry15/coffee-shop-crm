"use client"

import { useState } from "react"
import { ChevronLeft, ChevronRight, Package } from "lucide-react"
import { Status } from "@/app/components/commercial/pieces"

export function ProductPhoto({ images, title, status }: { images: string[]; title: string; status: string }) {
  const [index, setIndex] = useState(0)
  const current = images[index] ?? images[0]
  return <div className="merch-image cx-product-photo">
    {current ? (
      // eslint-disable-next-line @next/next/no-img-element
      <img src={current} alt={title} loading="lazy" decoding="async" referrerPolicy="no-referrer" />
    ) : <div className="cx-empty"><Package size={34} strokeWidth={1.2} /><span>No product photo</span></div>}
    <Status value={status} />
    {images.length > 1 && <div className="cx-photo-steps">
      <button aria-label={"Previous photo of " + title} onClick={() => setIndex((index + images.length - 1) % images.length)}><ChevronLeft size={17} /></button>
      <small>{index + 1} / {images.length}</small>
      <button aria-label={"Next photo of " + title} onClick={() => setIndex((index + 1) % images.length)}><ChevronRight size={17} /></button>
    </div>}
  </div>
}
