import { createClient } from "@/app/lib/supabase/server"
import { redirect } from "next/navigation"
import { toCents } from "./money"

export async function session() {
  const client = await createClient()
  const { data } = await client.auth.getUser()
  if (!data.user) redirect("/login")
  return client
}

export function fields(form: FormData) {
  const values: Record<string, string> = {}
  for (const [key, value] of form) {
    if (typeof value === "string" && !key.startsWith("$ACTION_")) values[key] = value.trim()
  }
  if ("amount" in values) {
    values.cents = toCents(values.amount) ?? ""
    delete values.amount
  }
  return values
}
