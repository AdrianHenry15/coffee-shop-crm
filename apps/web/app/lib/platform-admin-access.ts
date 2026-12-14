import "server-only"

import type { createClient } from "@/app/lib/supabase/server"

export async function getPlatformAdminRole(
  supabase: Awaited<ReturnType<typeof createClient>>,
  userId: string,
) {
  const { data, error } = await supabase
    .from("platform_admins")
    .select("role")
    .eq("user_id", userId)
    .maybeSingle()

  if (error || (data?.role !== "owner" && data?.role !== "admin")) {
    return null
  }

  return data.role
}
