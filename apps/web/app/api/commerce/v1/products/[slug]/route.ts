import { readProducts } from "@/app/lib/commerce/server/website-products"

export const runtime = "nodejs"
export const dynamic = "force-dynamic"

export async function GET(request: Request, { params }: { params: Promise<{ slug: string }> }) {
  return readProducts(request, (await params).slug)
}
