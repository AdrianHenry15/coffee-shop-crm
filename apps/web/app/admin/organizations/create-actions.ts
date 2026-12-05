"use server"

import { revalidatePath } from "next/cache"
import { createClient } from "@/app/lib/supabase/server"

export type CreatePlatformWorkspaceResult = {
  error?: string
  redirectTo?: string
}

function readText(formData: FormData, name: string) {
  const value = formData.get(name)
  return typeof value === "string" ? value.trim() : ""
}

export async function createPlatformWorkspace(
  formData: FormData,
): Promise<CreatePlatformWorkspaceResult> {
  const requestId = readText(formData, "requestId")
  const name = readText(formData, "name")
  const slug = readText(formData, "slug")
  const email = readText(formData, "email").toLowerCase()
  const timezone = readText(formData, "timezone")

  if (
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
      requestId,
    )
  ) {
    return { error: "Unable to identify this request. Refresh and try again." }
  }

  if (!name || name.length > 100) {
    return { error: "Enter a business name up to 100 characters." }
  }

  if (!slug || slug.length > 60 || !/^[a-z0-9]+(-[a-z0-9]+)*$/.test(slug)) {
    return {
      error:
        "Use a workspace URL up to 60 characters with lowercase letters, numbers, and single hyphens between words.",
    }
  }

  if (
    !email ||
    email.length > 254 ||
    !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
  ) {
    return { error: "Enter a valid business email." }
  }

  if (!timezone || timezone.length > 100) {
    return { error: "Select a business timezone." }
  }

  const supabase = await createClient()

  const {
    data: { user },
    error: authError,
  } = await supabase.auth.getUser()

  if (authError || !user) {
    return { error: "Sign in again before creating a client workspace." }
  }

  // The RPC verifies platform administrator access, email confirmation,
  // and current legal acceptance inside the database transaction.
  const { data: organizationId, error } = await supabase.rpc(
    "create_platform_workspace",
    {
      p_request_id: requestId,
      p_name: name,
      p_slug: slug,
      p_email: email,
      p_timezone: timezone,
    },
  )

  if (error) {
    if (error.code === "23505") {
      return {
        error:
          "That workspace URL is already in use. Check the organization directory before creating another workspace.",
      }
    }

    if (error.code === "22023") {
      return { error: error.message }
    }

    if (error.code === "42501") {
      return {
        error:
          "A verified platform administrator account with current legal acceptance is required.",
      }
    }

    console.error("Platform workspace creation failed.", {
      code: error.code,
    })

    return {
      error: "Unable to create the workspace. Please try again.",
    }
  }

  if (typeof organizationId !== "string") {
    return {
      error:
        "Unable to confirm workspace creation. Retry without changing the details.",
    }
  }

  revalidatePath("/admin/organizations")
  revalidatePath(`/admin/organizations/${organizationId}`)
  revalidatePath("/dashboard")

  return {
    redirectTo: `/org/${encodeURIComponent(slug)}/settings`,
  }
}
