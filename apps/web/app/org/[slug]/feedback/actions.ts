
"use server"

import { revalidatePath } from "next/cache"
import { redirect } from "next/navigation"

import { createClient } from "@/app/lib/supabase/server"
import { getOrganization } from "@/lib/organizations"

import {
  FEEDBACK_TITLE_MAX_LENGTH,
  FEEDBACK_DESCRIPTION_MAX_LENGTH,
  isFeedbackCategory,
  type FeedbackActionState,
} from "@/lib/feedback"

export async function createFeedback(
  _previousState: FeedbackActionState,
  formData: FormData,
): Promise<FeedbackActionState> {
  const slug = formData.get("slug")
  const category = formData.get("category")
  const rawTitle = formData.get("title")
  const rawDescription = formData.get("description")

  if (typeof slug !== "string" || !slug.trim()) {
    return {
      success: false,
      message: "A valid workspace is required.",
    }
  }

  if (!isFeedbackCategory(category)) {
    return {
      success: false,
      message: "Select a valid feedback category.",
    }
  }

  const title =
    typeof rawTitle === "string" ? rawTitle.trim() : ""

  const description =
    typeof rawDescription === "string"
      ? rawDescription.trim()
      : ""

  if (!title || title.length > FEEDBACK_TITLE_MAX_LENGTH) {
    return {
      success: false,
      message: "Enter a title between 1 and 150 characters.",
    }
  }

  if (
    !description ||
    description.length > FEEDBACK_DESCRIPTION_MAX_LENGTH
  ) {
    return {
      success: false,
      message:
        "Enter a description between 1 and 5,000 characters.",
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

  // Existing helper checks authentication, legal acceptance
  // and organization access.
  const organization = await getOrganization(slug)

  const { data: membership, error: membershipError } =
    await supabase
      .from("organization_members")
      .select("id")
      .eq("organization_id", organization.id)
      .eq("user_id", user.id)
      .eq("status", "active")
      .maybeSingle()

  if (membershipError || !membership) {
    return {
      success: false,
      message: "Active workspace membership is required.",
    }
  }

  const { error } = await supabase
    .from("product_feedback")
    .insert({
      organization_id: organization.id,
      submitted_by: user.id,
      category,
      title,
      description,
    })

  if (error) {
    return {
      success: false,
      message: "Unable to submit feedback. Please try again.",
    }
  }

  revalidatePath(`/org/${organization.slug}/feedback`)
  revalidatePath("/admin/feedback")

  return {
    success: true,
    message: "Thank you! Your feedback has been submitted.",
  }
}
