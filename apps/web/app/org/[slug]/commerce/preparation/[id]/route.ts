import { createClient } from "@/app/lib/supabase/server"
import { isCommerceUuid } from "@/app/lib/commerce/validation"

export async function GET(_request: Request, { params }: {
  params: Promise<{ slug: string; id: string }>
}) {
  const { slug, id } = await params
  const headers = { "Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff" }
  if (!isCommerceUuid(id)) return new Response(null, { status: 404, headers })
  const client = await createClient()
  const { data, error } = await client.rpc("commerce_fulfillment_action", {
    p_slug: slug, p_id: id, p_action: "printify", p_data: {},
  })
  if (error || !data) return new Response(null, { status: 404, headers })
  return Response.json(data, { headers: {
    ...headers, "Content-Disposition": 'attachment; filename="printify-order-' + id + '.json"',
  } })
}
