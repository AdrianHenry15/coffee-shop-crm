"use server"

import { revalidatePath } from "next/cache"
import { getWorkspaceAccess } from "@/app/lib/workspace-access"

export type LeadFormSettingsResult = {
  error?: string
  form?: {
    id: string
    enabled: boolean
    title: string
  }
}

export async function saveLeadFormSettings(
  slug: string,
  formData: FormData,
): Promise<LeadFormSettingsResult> {
  const { supabase, organization, canManageBusiness } =
    await getWorkspaceAccess(slug)

  if (!canManageBusiness) {
    return {
      error: "Only workspace owners and admins can manage the contact form.",
    }
  }

  const rawTitle = formData.get("title")
  const title = typeof rawTitle === "string" ? rawTitle.trim() : ""
  const enabled = formData.get("enabled") === "yes"

  if (!title || title.length > 100) {
    return { error: "Enter a form title containing 1–100 characters." }
  }

  const { data: formId, error } = await supabase.rpc(
    "configure_organization_lead_form",
    {
      p_organization_id: organization.id,
      p_enabled: enabled,
      p_title: title,
    },
  )

  if (error || typeof formId !== "string") {
    return { error: "Unable to save contact form settings. Please try again." }
  }

  revalidatePath(`/org/${slug}/settings`)
  revalidatePath(`/contact/${formId}`)

  return {
    form: {
      id: formId,
      enabled,
      title,
    },
  }
}