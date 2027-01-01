import { createClient } from "@supabase/supabase-js"
import { createHash, randomUUID } from "node:crypto"
import { readFileSync } from "node:fs"
import { basename } from "node:path"
import { execFileSync } from "node:child_process"

const [organizationId, variantId, file, contentType] =
  process.argv.slice(2)

const uuid =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

if (
  !uuid.test(organizationId ?? "") ||
  !uuid.test(variantId ?? "") ||
  !file ||
  !contentType
) {
  throw new Error("Organization, variant, file and content type required")
}

const config = readFileSync(0, "utf8")

const key = config.match(
  /^SERVICE_ROLE_KEY="?([^"\r\n]+)"?$/m
)?.[1] ?? config.match(
  /^SECRET_KEY="?([^"\r\n]+)"?$/m
)?.[1]

if (!key) {
  throw new Error("Local Supabase service credential unavailable")
}

const supabase = createClient(
  "http://127.0.0.1:55021",
  key,
  {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
    },
  },
)

const bytes = readFileSync(file)
const fileName = basename(file)
const sha256 = createHash("sha256")
  .update(bytes)
  .digest("hex")

if (
  bytes.length < 1 ||
  bytes.length > 52428800
) {
  throw new Error("Invalid file size")
}

const assetId = randomUUID()

function sql(statement, variables = {}) {
  const args = [
    "exec", "-i",
    "supabase_db_tgs-crm-commerce-002",
    "psql", "-X", "-qAt",
    "-U", "postgres",
    "-d", "postgres",
    "-v", "ON_ERROR_STOP=1",
  ]

  for (const [name, value] of Object.entries(variables)) {
    args.push("-v", `${name}=${value}`)
  }

  return execFileSync("docker.exe", args, {
    input: statement,
    encoding: "utf8",
    windowsHide: true,
  }).trim()
}

const variables = {
  org: organizationId,
  variant: variantId,
  asset: assetId,
  name: fileName,
  type: contentType,
  size: String(bytes.length),
  hash: sha256,
}

const objectPath = sql(`
BEGIN;

INSERT INTO public.commerce_digital_assets (
    id, organization_id, file_name,
    content_type, size_bytes, sha256
)
VALUES (
    :'asset'::uuid,
    :'org'::uuid,
    :'name',
    :'type',
    :'size'::bigint,
    :'hash'
);

INSERT INTO public.commerce_variant_assets (
    organization_id, variant_id, asset_id
)
VALUES (
    :'org'::uuid,
    :'variant'::uuid,
    :'asset'::uuid
);

UPDATE public.commerce_digital_assets
SET status = 'reserved'
WHERE id = :'asset'::uuid
RETURNING object_path;

COMMIT;
`, variables)

if (
  !objectPath.startsWith(`${organizationId}/`) ||
  !objectPath.endsWith(`/${assetId}`)
) {
  throw new Error("Invalid reserved asset path")
}

try {
  const bucket = supabase.storage.from("commerce-assets")

  const upload = await bucket.upload(
    objectPath,
    bytes,
    {
      contentType,
      upsert: false,
      cacheControl: "60",
    },
  )

  if (upload.error) {
    throw new Error(upload.error.message)
  }

  const download = await bucket.download(objectPath)

  if (download.error || !download.data) {
    throw new Error("Stored file verification unavailable")
  }

  const storedBytes = Buffer.from(
    await download.data.arrayBuffer()
  )

  const storedHash = createHash("sha256")
    .update(storedBytes)
    .digest("hex")

  if (
    storedHash !== sha256 ||
    storedBytes.length !== bytes.length
  ) {
    throw new Error("Stored file integrity mismatch")
  }

  sql(`
    UPDATE public.commerce_digital_assets
    SET status = 'ready'
    WHERE id = :'asset'::uuid
      AND status = 'reserved';
  `, variables)

  console.log("Digital product asset uploaded")
  console.log("Asset ID:", assetId)
  console.log("Filename:", fileName)
  console.log("Bytes:", bytes.length)
  console.log("SHA-256:", sha256)
  console.log("Status: ready")

} catch (error) {
  sql(`
    UPDATE public.commerce_digital_assets
    SET status = 'quarantined'
    WHERE id = :'asset'::uuid
      AND status = 'reserved';
  `, variables)

  throw error
}
