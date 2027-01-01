import { createClient } from "@/app/lib/supabase/server"
import { redirect } from "next/navigation"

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
  return values
}

export const panel = "rounded-xl border border-border bg-surface p-4 space-y-3"
export const formStyle = "flex flex-wrap items-end gap-3 [&_input]:min-w-0 [&_input]:max-w-full [&_input]:rounded-md [&_input]:border [&_input]:border-border [&_input]:bg-surface [&_input]:p-2 [&_select]:max-w-full [&_select]:rounded-md [&_select]:border [&_select]:border-border [&_select]:bg-surface [&_select]:p-2 [&_button]:rounded-md [&_button]:bg-primary [&_button]:text-primary-foreground [&_button]:px-4 [&_button]:py-2"
export function usd(cents: number) {
  return new Intl.NumberFormat("en-US", { currency: "USD", style: "currency" }).format(cents / 100)
}
