"use server"

import { createHash, randomBytes } from "node:crypto"
import { revalidatePath } from "next/cache"
import { getAuthConfig } from "@/app/lib/auth/config"
import { getWorkspaceAccess } from "@/app/lib/workspace-access"

export async function sendEstimateReview(slug: string, estimateId: string) {
  const { supabase, organization, canManageBusiness } =
    await getWorkspaceAccess(slug)

  if (!canManageBusiness) {
    return { error: "Only workspace owners and admins can send estimates." }
  }

  const apiKey = process.env.RESEND_API_KEY
  const from = process.env.RESEND_FROM_EMAIL

  if (!apiKey || !from) {
    return { error: "Estimate email is temporarily unavailable." }
  }

  const { siteUrl } = getAuthConfig()
  const token = randomBytes(32).toString("hex")
  const tokenHash = createHash("sha256").update(token).digest("hex")
  const reviewUrl = new URL(`/estimate-review/${token}`, siteUrl).toString()

  const { data: recipient, error } = await supabase.rpc(
    "issue_estimate_review_link",
    {
      p_organization_id: organization.id,
      p_estimate_id: estimateId,
      p_token_hash: tokenHash,
    },
  )

  if (error || typeof recipient !== "string") {
    return {
      error:
        error?.code === "22023"
          ? error.message
          : "Unable to issue the estimate link. Reload the estimate and try again.",
    }
  }

  let emailSubmitted = false

  try {
    const response = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
        "Idempotency-Key": `estimate-review/${tokenHash}`,
      },
      body: JSON.stringify({
        from,
        to: [recipient],
        subject: "Your estimate is ready to review",
        text: [
          `${organization.name} has prepared an estimate for you.`,
          "",
          "Review the line items and total, then accept or decline:",
          reviewUrl,
          "",
          "This link expires in 7 days. Anyone with the link can review and respond, so please keep it private.",
          "If you received this email by mistake, you can ignore it.",
        ].join("\n"),
      }),
      cache: "no-store",
      signal: AbortSignal.timeout(10_000),
    })

    emailSubmitted = response.ok

    if (!emailSubmitted) {
      console.error("Resend rejected estimate email submission.", {
        status: response.status,
      })
    }
  } catch {
    console.error("Unable to confirm estimate email submission.")
  }

  revalidatePath(`/org/${slug}/estimates`)
  revalidatePath(`/org/${slug}/estimates/${estimateId}`)

  return { reviewUrl, emailSubmitted }
}

export async function revokeEstimateReview(slug: string, estimateId: string) {
  const { supabase, organization, canManageBusiness } =
    await getWorkspaceAccess(slug)

  if (!canManageBusiness) {
    throw new Error("Only workspace owners and admins can revoke review links.")
  }

  const { data: revoked, error } = await supabase.rpc(
    "revoke_estimate_review_link",
    {
      p_organization_id: organization.id,
      p_estimate_id: estimateId,
    },
  )

  if (error) {
    throw new Error("Unable to revoke the review link.")
  }

  revalidatePath(`/org/${slug}/estimates/${estimateId}`)

  return revoked === true
}
