import "server-only"

import { request } from "node:http"
import { getAuthConfig } from "@/app/lib/auth/config"

type WorkspaceInvitationEmail = {
  invitationId: string
  workspaceName: string
  email: string
  role: "admin" | "member"
}

export type InvitationDelivery =
  | "provider-accepted"
  | "mailpit-captured"
  | "not-sent"
  | "rejected"
  | "unconfirmed"

const subject = "You’re invited to a CoffeeShopCRM workspace"

function isLoopbackHttp(value: string) {
  const url = new URL(value)
  return (
    url.protocol === "http:" &&
    ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname)
  )
}

function isRejected(status: number) {
  // A timeout or idempotency conflict can leave an earlier submission unknown.
  return status >= 400 && status < 500 && status !== 408 && status !== 409
}

function hasMessageId(result: unknown, key: "id" | "ID") {
  if (typeof result !== "object" || result === null) return false
  const id = (result as Record<string, unknown>)[key]
  return typeof id === "string" && id.trim().length > 0
}

function captureInMailpit(
  email: string,
  text: string,
): Promise<InvitationDelivery> {
  const body = JSON.stringify({
    From: { Email: "crm@example.invalid" },
    To: [{ Email: email }],
    Subject: subject,
    Text: text,
  })

  return new Promise((resolve) => {
    // A direct loopback request avoids proxy configuration and never follows redirects.
    const req = request(
      "http://127.0.0.1:54424/api/v1/send",
      {
        agent: false,
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Content-Length": Buffer.byteLength(body),
        },
        signal: AbortSignal.timeout(3_000),
      },
      async (response) => {
        const status = response.statusCode ?? 0
        if (status !== 200) {
          response.destroy()
          resolve(isRejected(status) ? "rejected" : "unconfirmed")
          return
        }

        try {
          response.setEncoding("utf8")
          let received = ""
          for await (const chunk of response) {
            received += chunk
            if (received.length > 8_192) {
              resolve("unconfirmed")
              return
            }
          }
          resolve(
            hasMessageId(JSON.parse(received), "ID")
              ? "mailpit-captured"
              : "unconfirmed",
          )
        } catch {
          resolve("unconfirmed")
        }
      },
    )

    req.on("error", () => resolve("unconfirmed"))
    req.end(body)
  })
}

export async function sendWorkspaceInvitationEmail({
  invitationId,
  workspaceName,
  email,
  role,
}: WorkspaceInvitationEmail): Promise<InvitationDelivery> {
  const mode = process.env.WORKSPACE_INVITATION_EMAIL_MODE ?? "resend"
  const apiKey = process.env.RESEND_API_KEY
  const from = process.env.RESEND_FROM_EMAIL

  if (mode !== "mailpit" && (mode !== "resend" || !apiKey || !from)) {
    console.error("Workspace invitation email configuration is unavailable.")
    return "not-sent"
  }

  let siteUrl: string
  try {
    siteUrl = getAuthConfig().siteUrl
    if (
      mode === "mailpit" &&
      (process.env.NODE_ENV !== "development" ||
        process.env.VERCEL === "1" ||
        !isLoopbackHttp(siteUrl) ||
        !isLoopbackHttp(process.env.NEXT_PUBLIC_SUPABASE_URL ?? "") ||
        !/^[\w.+-]+@example\.invalid$/i.test(email))
    ) {
      console.error("Mailpit workspace invitation capture is disabled for this request.")
      return "not-sent"
    }
  } catch {
    console.error("Workspace invitation email requires a valid site configuration.")
    return "not-sent"
  }

  const text = [
    `You’ve been invited to join ${workspaceName} on CoffeeShopCRM.`,
    "",
    `Your invited role: ${role === "admin" ? "Admin" : "Member"}.`,
    "",
    `Sign in using ${email}, then review and accept your invitation:`,
    new URL("/dashboard", siteUrl).toString(),
    "",
    "Don’t have an account? Create one using the invited email:",
    new URL("/signup", siteUrl).toString(),
    "",
    "Confirm your account email before accepting the invitation.",
    "Invitations expire after 7 days. Workspace member capacity is checked when you accept.",
    "",
    "If you weren’t expecting this invitation, you can ignore this email.",
    "",
    "CoffeeShopCRM",
    "Operated by Third Generation Studios",
  ]

  if (mode === "mailpit") {
    return captureInMailpit(email, text.join("\n"))
  }

  text.push("Questions? ahenry@thirdgenerationstudios.com")
  try {
    const response = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
        "Idempotency-Key": `workspace-invitation/${invitationId}`,
      },
      body: JSON.stringify({
        from,
        to: [email],
        reply_to: "ahenry@thirdgenerationstudios.com",
        subject,
        text: text.join("\n"),
      }),
      cache: "no-store",
      signal: AbortSignal.timeout(10_000),
    })

    if (!response.ok) {
      console.error("Resend did not confirm workspace invitation email submission.", {
        status: response.status,
      })
      return isRejected(response.status) ? "rejected" : "unconfirmed"
    }

    const result: unknown = await response.json()

    return hasMessageId(result, "id") ? "provider-accepted" : "unconfirmed"
  } catch {
    console.error("Unable to confirm workspace invitation email submission.")
    return "unconfirmed"
  }
}
