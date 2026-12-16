"use server"

import { revalidatePath } from "next/cache"
import { createClient } from "@/app/lib/supabase/server"

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

function utcTime(value: FormDataEntryValue | null) {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(value)) {
    return null
  }
  const date = new Date(`${value}:00Z`)
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 16) === value
    ? date.toISOString()
    : null
}

function mutationError(error: { code: string; message: string }) {
  if (error.code === "42501") return "Platform administrator access is required."
  if (["P0001", "P0002", "22023"].includes(error.code)) return error.message
  return "Unable to update managed Partner access. Check the grant list before retrying."
}

export async function grantManagedPartner(organizationId: string, grantId: string, form: FormData) {
  if (!uuid.test(organizationId) || !uuid.test(grantId)) return "Invalid workspace or grant ID."

  const start = utcTime(form.get("startsAt"))
  const duration = form.get("duration") ?? "fixed-term"
  const end = duration === "fixed-term" ? utcTime(form.get("endsAt")) : null
  const reference = form.get("agreementRef")
  if (duration !== "ongoing" && duration !== "fixed-term") return "Select an agreement duration."
  if (!start) return "Enter a valid UTC start time."
  if (duration === "fixed-term" && (!end || end <= start)) {
    return "Enter a valid UTC end time later than the start."
  }
  if (typeof reference !== "string" || !/^[A-Za-z0-9][A-Za-z0-9._:/-]{0,99}$/.test(reference)) {
    return "Enter an opaque agreement reference of up to 100 characters."
  }

  // Use the signed-in operator's session. The RPC checks and locks their
  // platform role and records the actual actor in the audit log.
  const supabase = await createClient()
  const { error } = await supabase.rpc("grant_crm_partner_access", {
    org_uuid: organizationId,
    grant_uuid: grantId,
    starts_at: start,
    ends_at: end,
    agreement_ref: reference,
  })
  if (error) return mutationError(error)

  revalidatePath(`/admin/organizations/${organizationId}`)
  return null
}

export async function revokeManagedPartner(organizationId: string, grantId: string) {
  if (!uuid.test(organizationId) || !uuid.test(grantId)) return "Invalid workspace or grant ID."

  const supabase = await createClient()
  const { error } = await supabase.rpc("revoke_crm_partner_access", {
    org_uuid: organizationId,
    grant_uuid: grantId,
  })
  if (error) return mutationError(error)

  revalidatePath(`/admin/organizations/${organizationId}`)
  return null
}
