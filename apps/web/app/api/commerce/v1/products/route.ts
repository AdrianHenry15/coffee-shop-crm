import { readProducts } from "@/app/lib/commerce/server/website-products"

export const runtime = "nodejs"
export const dynamic = "force-dynamic"

export function GET(request: Request) {
  return readProducts(request)
}
