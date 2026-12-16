import { createHash } from "node:crypto"
import type { Metadata } from "next"
import { notFound, redirect } from "next/navigation"
import { createAdminClient } from "@/app/lib/supabase/admin"

export const dynamic = "force-dynamic"
export const runtime = "nodejs"

export const metadata: Metadata = {
  title: "Review your estimate | CoffeeShopCRM",
  robots: { index: false, follow: false },
  referrer: "no-referrer",
}

type ReviewItem = {
  description: string
  quantity: number
  unit_price_cents: number
}

function isReviewItem(value: unknown): value is ReviewItem {
  if (!value || typeof value !== "object") return false

  const item = value as Partial<ReviewItem>

  return (
    typeof item.description === "string" &&
    typeof item.quantity === "number" &&
    Number.isSafeInteger(item.quantity) &&
    item.quantity > 0 &&
    typeof item.unit_price_cents === "number" &&
    Number.isSafeInteger(item.unit_price_cents) &&
    item.unit_price_cents >= 0
  )
}

const usd = new Intl.NumberFormat("en-US", {
  style: "currency",
  currency: "USD",
})

function formatMoney(cents: bigint) {
  const hundred = BigInt(100)
  const fraction = (cents % hundred).toString().padStart(2, "0")

  return usd
    .formatToParts(cents / hundred)
    .map((part) => (part.type === "fraction" ? fraction : part.value))
    .join("")
}

export default async function EstimateReviewPage({
  params,
  searchParams,
}: {
  params: Promise<{ token: string }>
  searchParams: Promise<{ error?: string }>
}) {
  const { token } = await params
  const { error: responseError } = await searchParams

  if (!/^[0-9a-f]{64}$/.test(token)) notFound()

  const tokenHash = createHash("sha256").update(token).digest("hex")
  const reviewPath = `/estimate-review/${token}`

  const { data, error } = await createAdminClient().rpc(
    "get_estimate_customer_review",
    { p_token_hash: tokenHash },
  )

  if (error) throw new Error("Unable to load the estimate.")
  const review = data?.[0]
  if (!review) notFound()

  const items = review.items

  if (
    !Array.isArray(items) ||
    items.length === 0 ||
    !items.every(isReviewItem)
  ) {
    throw new Error("Unable to display the estimate items.")
  }

  const lineTotals = items.map(
    (item) => BigInt(item.quantity) * BigInt(item.unit_price_cents),
  )
  const total = lineTotals.reduce((sum, cents) => sum + cents, BigInt(0))

  async function recordResponse(formData: FormData) {
    "use server"

    const response = formData.get("response")

    if (response !== "accepted" && response !== "declined") {
      redirect(`${reviewPath}?error=response`)
    }

    const { error } = await createAdminClient().rpc(
      "respond_to_estimate_review",
      {
        p_token_hash: tokenHash,
        p_response: response,
      },
    )

    if (error?.code === "P0002" || error?.code === "23514") {
      redirect(reviewPath)
    }

    if (error) {
      redirect(`${reviewPath}?error=response`)
    }

    redirect(reviewPath)
  }

  return (
    <main className="min-h-screen bg-background px-4 py-12 text-foreground">
      <article className="mx-auto max-w-2xl space-y-6 rounded-xl border border-border bg-surface p-6 sm:p-8">
        <header className="space-y-2">
          <p className="wrap-break-word text-sm font-medium text-primary">
            {review.workspace_name}
          </p>
          <h1 className="font-mono text-3xl font-semibold">Your estimate</h1>
          <p className="text-sm capitalize text-muted">{review.status}</p>
        </header>

        <ul className="divide-y divide-border border-y border-border">
          {items.map((item, index) => (
            <li
              key={index}
              className="flex flex-wrap items-start justify-between gap-3 py-4">
              <div className="min-w-0">
                <p className="whitespace-pre-wrap wrap-break-word">
                  {item.description}
                </p>
                <p className="text-sm text-muted">
                  {item.quantity} × {formatMoney(BigInt(item.unit_price_cents))}
                </p>
              </div>
              <p className="font-mono font-semibold">
                {formatMoney(lineTotals[index])}
              </p>
            </li>
          ))}
        </ul>

        <p className="flex justify-between gap-4 font-mono text-lg font-semibold">
          <span>Total</span>
          <span>{formatMoney(total)}</span>
        </p>

        {review.status === "sent" ? (
          <form action={recordResponse} className="space-y-4">
            <p className="text-sm text-muted">
              Review the work and total above. Your response will be recorded
              for {review.workspace_name}.
            </p>

            {responseError === "response" && (
              <p role="alert" className="text-sm text-destructive">
                Unable to record your response. Please try again.
              </p>
            )}

            <div className="flex flex-wrap gap-3">
              <button
                type="submit"
                name="response"
                value="accepted"
                className="rounded-lg bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground">
                Accept estimate
              </button>
              <button
                type="submit"
                name="response"
                value="declined"
                className="rounded-lg border border-border px-4 py-2 text-sm font-medium">
                Decline estimate
              </button>
            </div>
          </form>
        ) : (
          <p className="text-sm text-muted">
            This estimate has been {review.status}.
          </p>
        )}
      </article>
    </main>
  )
}
