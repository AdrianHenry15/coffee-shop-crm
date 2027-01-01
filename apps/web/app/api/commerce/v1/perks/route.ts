import { createHash } from "node:crypto"
import { catalogJson } from "@/app/lib/catalog/website-api"
import { createAdminClient } from "@/app/lib/supabase/admin"

export async function GET(request: Request) {
  const key = /^Bearer (commerce_read_[a-f0-9]{64})$/.exec(request.headers.get("authorization") ?? "")
  if (!key) return catalogJson({ error: "Invalid credentials" }, 401)
  const { data, error } = await createAdminClient().rpc("commerce_read_perks", {
    p_key_hash: createHash("sha256").update(key[1]).digest("hex"),
  })
  if (error) return catalogJson({ error: "Perks unavailable" }, 503)
  if (!data) return catalogJson({ error: "Invalid credentials" }, 401)
  if (typeof data === "object" && "retryAfter" in data) return catalogJson(data, 429)
  return catalogJson(data, 200)
}
