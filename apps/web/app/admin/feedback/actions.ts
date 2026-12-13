"use server"

import { revalidatePath } from "next/cache"
import { redirect } from "next/navigation"

import { createClient } from "@/app/lib/supabase/server"
import { requireCurrentLegalAcceptance } from "@/app/lib/legal/access"

import {
  isFeedbackStatus,
  isFeedbackPriority,
  type FeedbackActionState,
} from "@/lib/feedback"

export async function updateFeedback(
  _previousState: FeedbackActionState,
  formData: FormData,
): Promise<FeedbackActionState> {
  const id = formData.get("id")
  const status = formData.get("status")
  const priority = formData.get("priority")

  if (
    typeof id !== "string" ||
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)
  ) {
    return {
      success: false,
      message: "Invalid feedback submission.",
    }
  }

  if (!isFeedbackStatus(status) || !isFeedbackPriority(priority)) {
    return {
      success: false,
      message: "Invalid feedback status or priority.",
    }
  }

  const supabase = await createClient()

  const {
    data: { user },
    error: authError,
  } = await supabase.auth.getUser()

  if (authError || !user) {
    redirect("/login")
  }

  await requireCurrentLegalAcceptance()

  const { data: administrator, error: adminError } = await supabase
    .from("platform_admins")
    .select("role")
    .eq("user_id", user.id)
    .maybeSingle()

  if (
    adminError ||
    !administrator ||
    !["owner", "admin"].includes(administrator.role)
  ) {
    return {
      success: false,
      message: "Platform administrator access is required.",
    }
  }

  const { data: updated, error } = await supabase
    .from("product_feedback")
    .update({
      status,
      priority,
    })
    .eq("id", id)
    .select("id")
    .single()

  if (error || !updated) {
    return {
      success: false,
      message: "Unable to update feedback.",
    }
  }

  revalidatePath("/admin/feedback")
  revalidatePath("/org/[slug]/feedback", "page")

  return {
    success: true,
    message: "Feedback updated successfully.",
  }
}
