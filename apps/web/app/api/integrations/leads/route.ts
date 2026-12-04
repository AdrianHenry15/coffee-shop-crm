import { createHash } from "node:crypto"
import { NextResponse } from "next/server"
import { createAdminClient } from "@/app/lib/supabase/admin"

export const runtime = "nodejs"

const MAX_BODY_BYTES = 98_304

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

type Submission = {
  submissionId: string
  name: string
  email: string
  phone: string
  message: string
}

class BodyError extends Error {
  constructor(
    message: string,
    readonly status: number,
  ) {
    super(message)
    this.name = "BodyError"
  }
}

function reply(status: number, message: string) {
  const response = NextResponse.json(
    {
      success: status === 200,
      message,
    },
    { status },
  )

  response.headers.set("Cache-Control", "private, no-store")
  response.headers.set("X-Content-Type-Options", "nosniff")

  if (status === 401) {
    response.headers.set("WWW-Authenticate", 'Bearer realm="website-leads"')
  }

  if (status === 429) {
    response.headers.set("Retry-After", "600")
  }

  return response
}

async function readJson(request: Request): Promise<unknown> {
  const contentType = request.headers
    .get("content-type")
    ?.split(";")[0]
    .trim()
    .toLowerCase()

  if (contentType !== "application/json") {
    throw new BodyError("Expected a JSON request.", 415)
  }

  const reader = request.body?.getReader()

  if (!reader) {
    throw new BodyError("Missing request body.", 400)
  }

  const chunks: Uint8Array[] = []
  let size = 0

  try {
    while (true) {
      const { done, value } = await reader.read()

      if (done) break

      size += value.byteLength

      if (size > MAX_BODY_BYTES) {
        await reader.cancel()
        throw new BodyError("Request is too large.", 413)
      }

      chunks.push(value)
    }
  } finally {
    reader.releaseLock()
  }

  try {
    return JSON.parse(Buffer.concat(chunks).toString("utf8"))
  } catch {
    throw new BodyError("Invalid JSON request.", 400)
  }
}

function parseSubmission(body: unknown): Submission | null {
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    return null
  }

  const fields = body as Record<string, unknown>

  if (
    typeof fields.submissionId !== "string" ||
    !uuidPattern.test(fields.submissionId) ||
    typeof fields.name !== "string" ||
    typeof fields.email !== "string" ||
    typeof fields.phone !== "string" ||
    typeof fields.message !== "string"
  ) {
    return null
  }

  const name = fields.name.trim()
  const email = fields.email.trim().toLowerCase()
  const phone = fields.phone.trim()
  const message = fields.message.trim()
  const phoneDigits = phone.replace(/\D/g, "")

  if (
    !name ||
    name.length > 200 ||
    !email ||
    email.length > 254 ||
    !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
    phone.length > 50 ||
    (phone !== "" && (phoneDigits.length < 7 || phoneDigits.length > 15)) ||
    !message ||
    message.length > 16_000
  ) {
    return null
  }

  return {
    submissionId: fields.submissionId,
    name,
    email,
    phone,
    message,
  }
}

export async function POST(request: Request) {
  const authorization = request.headers.get("authorization") ?? ""

  const match = /^Bearer (crm_lead_[0-9a-f]{64})$/.exec(authorization)

  if (!match) {
    return reply(401, "Website connection is unavailable.")
  }

  let body: unknown

  try {
    body = await readJson(request)
  } catch (error) {
    if (error instanceof BodyError) {
      return reply(error.status, error.message)
    }

    return reply(400, "Unable to read this submission.")
  }

  const submission = parseSubmission(body)

  if (!submission) {
    return reply(400, "Check the contact details and message length.")
  }

  // The website receives its own submission key.
  // Supabase service credentials remain inside CoffeeShopCRM.
  const apiKeyHash = createHash("sha256").update(match[1]).digest("hex")

  try {
    const admin = createAdminClient()

    // Authorization, connection status, workspace selection,
    // retry handling, and insertion happen in one transaction.
    const { error } = await admin.rpc("submit_website_lead", {
      p_api_key_hash: apiKeyHash,
      p_submission_id: submission.submissionId,
      p_name: submission.name,
      p_email: submission.email,
      p_phone: submission.phone,
      p_message: submission.message,
    })

    if (error) {
      if (error.code === "42501" || error.code === "P0002") {
        return reply(401, "Website connection is unavailable.")
      }

      if (error.code === "22023") {
        return reply(
          400,
          "Invalid submission or submission ID already used for different content.",
        )
      }

      if (
        error.code === "P0001" &&
        error.message === "Contact form submission limit reached"
      ) {
        return reply(429, "This form is busy. Please try again later.")
      }

      // Do not expose contact data, credentials, or subscription details.
      console.error("Website lead submission was rejected.", {
        code: error.code,
      })

      return reply(503, "Unable to save this inquiry. Please try again later.")
    }

    return reply(200, "Your inquiry was received.")
  } catch {
    console.error("Website lead submission service was unavailable.")

    return reply(503, "Inquiry submission is temporarily unavailable.")
  }
}
