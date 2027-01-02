import { createClient } from "@/app/lib/supabase/server"

export async function GET(_: Request, { params }: { params: Promise<{ id: string }> }) {
  const { id } = await params
  const client = await createClient()
  const { data: auth } = await client.auth.getUser()
  const unavailable = () => new Response("Image unavailable", { status: 404 })
  if (!auth.user || !/^[0-9a-f-]{36}$/.test(id)) return unavailable()
  const { data } = await client.storage.from("consumer-receipts").download(auth.user.id + "/" + id)
  if (!data || !["image/jpeg", "image/png", "image/webp"].includes(data.type)) return unavailable()
  return new Response(data, { headers: {
    "Content-Type": data.type,
    "Cache-Control": "private, no-store",
    "X-Content-Type-Options": "nosniff",
    "Content-Security-Policy": "default-src 'none'; sandbox",
  } })
}
