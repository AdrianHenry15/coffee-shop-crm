"use server"

import { createHash, randomBytes } from "node:crypto"
import { revalidatePath } from "next/cache"
import { getWorkspaceAccess } from "@/app/lib/workspace-access"

export type WebsiteLeadActionResult = {
  error?: string
  message?: string
  key?: string
}

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

async function issueKey(
  slug: string,
  command:
    | { operation: "create"; name: string }
    | { operation: "rotate"; connectionId: string },
): Promise<WebsiteLeadActionResult> {
  const { supabase, organization, canManageBusiness } =
    await getWorkspaceAccess(slug)

  if (!canManageBusiness) {
    return {
      error: "Only workspace owners and admins can manage website connections.",
    }
  }

  const { data: connections, error: listError } = await supabase.rpc(
    "list_website_lead_connections",
    { p_organization_id: organization.id },
  )

  if (listError) {
    return { error: "Unable to load website connections. Please try again." }
  }

  let name: string
  let enabled = false

  if (command.operation === "create") {
    name = command.name.trim()

    if ((connections ?? []).some((connection) => connection.name === name)) {
      return {
        error:
          "That connection already exists. Use Rotate key to replace its credential.",
      }
    }
  } else {
    const connection = (connections ?? []).find(
      (entry) => entry.id === command.connectionId,
    )

    if (!connection) {
      return { error: "Connection not found. Refresh the page." }
    }

    name = connection.name
    enabled = connection.enabled
  }

  const key = `crm_lead_${randomBytes(32).toString("hex")}`
  const hash = createHash("sha256").update(key).digest("hex")

  const { data: connectionId, error } = await supabase.rpc(
    "configure_website_lead_connection",
    {
      p_organization_id: organization.id,
      p_name: name,
      p_api_key_hash: hash,
      p_enabled: enabled,
    },
  )

  if (error || typeof connectionId !== "string") {
    return {
      error:
        "Unable to save the connection. Save your contact form settings first, then try again.",
    }
  }

  revalidatePath(`/org/${slug}/settings`)

  return {
    key,
    message:
      command.operation === "create"
        ? "Connection created. Copy and save your API key now. After configuring your website, click Enable to start receiving inquiries."
        : "API key replaced. The previous key no longer works. Update your website’s configuration with the new key.",
  }
}

export async function createWebsiteLeadConnection(
  slug: string,
  rawName: string,
): Promise<WebsiteLeadActionResult> {
  if (
    typeof rawName !== "string" ||
    !rawName.trim() ||
    rawName.trim().length > 100
  ) {
    return { error: "Enter a connection name up to 100 characters." }
  }

  return issueKey(slug, {
    operation: "create",
    name: rawName,
  })
}

export async function rotateWebsiteLeadConnection(
  slug: string,
  connectionId: string,
): Promise<WebsiteLeadActionResult> {
  if (typeof connectionId !== "string" || !uuidPattern.test(connectionId)) {
    return { error: "Invalid website connection." }
  }

  return issueKey(slug, {
    operation: "rotate",
    connectionId,
  })
}

export async function setWebsiteLeadConnectionEnabled(
  slug: string,
  connectionId: string,
  enabled: boolean,
): Promise<WebsiteLeadActionResult> {
  if (
    typeof connectionId !== "string" ||
    !uuidPattern.test(connectionId) ||
    typeof enabled !== "boolean"
  ) {
    return { error: "Invalid website connection." }
  }

  const { supabase, organization, canManageBusiness } =
    await getWorkspaceAccess(slug)

  if (!canManageBusiness) {
    return {
      error: "Only workspace owners and admins can manage website connections.",
    }
  }

  const { error } = await supabase.rpc("set_website_lead_connection_enabled", {
    p_organization_id: organization.id,
    p_connection_id: connectionId,
    p_enabled: enabled,
  })

  if (error) {
    return { error: "Unable to update the connection. Refresh and try again." }
  }

  revalidatePath(`/org/${slug}/settings`)

  return {
    message: enabled
      ? "Website connection enabled. The workspace contact form must also be enabled to receive inquiries."
      : "Website connection disabled.",
  }
}
