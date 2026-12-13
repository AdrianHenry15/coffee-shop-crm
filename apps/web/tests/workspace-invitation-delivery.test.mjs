import assert from "node:assert/strict"
import { EventEmitter } from "node:events"
import { readFileSync } from "node:fs"
import { PassThrough } from "node:stream"
import { test } from "node:test"
import ts from "typescript"

function loadAppModule(file, dependencies) {
  const source = readFileSync(new URL(`../app/${file}`, import.meta.url), "utf8")
  const { outputText } = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  })
  const output = { exports: {} }
  new Function("require", "module", "exports", outputText)((name) => {
    assert.ok(Object.hasOwn(dependencies, name), name)
    return dependencies[name]
  }, output, output.exports)
  return output.exports
}

const invitationId = "6a04705c-196b-46d9-a867-ee7693a907de"
const command = { operation: "invite", email: "  Member@Example.invalid ", role: "member" }

test("workspace invitation persistence and delivery", async (t) => {
  const config = {
    NODE_ENV: "development",
    NEXT_PUBLIC_SITE_URL: "http://127.0.0.1:3187",
    NEXT_PUBLIC_SUPABASE_URL: "http://127.0.0.1:54421",
    WORKSPACE_INVITATION_EMAIL_MODE: undefined,
    RESEND_API_KEY: undefined,
    RESEND_FROM_EMAIL: undefined,
    VERCEL: undefined,
  }
  const originalEnv = Object.fromEntries(Object.keys(config).map((key) => [key, process.env[key]]))
  const originalFetch = globalThis.fetch
  function configure(values) {
    for (const [key, value] of Object.entries(values)) {
      if (value === undefined) delete process.env[key]
      else process.env[key] = value
    }
  }
  t.after(() => {
    configure(originalEnv)
    globalThis.fetch = originalFetch
  })

  const calls = []
  let resend
  let capture
  let role
  let persistError
  const authConfig = loadAppModule("lib/auth/config.ts", { "server-only": {} })
  const sender = loadAppModule("lib/email/workspace-invitation.ts", {
    "server-only": {},
    "@/app/lib/auth/config": authConfig,
    "node:http": {
      request(url, options, onResponse) {
        assert.equal(url, "http://127.0.0.1:54424/api/v1/send")
        assert.equal(options.agent, false)
        assert.equal(options.method, "POST")
        const request = new EventEmitter()
        request.end = (body) => {
          calls.push("mailpit")
          const message = JSON.parse(body)
          assert.deepEqual(message.From, { Email: "crm@example.invalid" })
          assert.deepEqual(message.To, [{ Email: "member@example.invalid" }])
          assert.match(message.Text, /http:\/\/127\.0\.0\.1:3187\/dashboard/)
          assert.doesNotMatch(message.Text, new RegExp(invitationId))
          if (capture.error) {
            request.emit("error", capture.error)
          } else {
            const response = new PassThrough()
            response.statusCode = capture.status
            void onResponse(response)
            response.end(capture.body)
          }
        }
        return request
      },
    },
  })
  const { manageWorkspaceTeam } = loadAppModule("org/[slug]/settings/team-actions.ts", {
    "next/cache": { revalidatePath() {} },
    "@/lib/organizations": { getOrganization: async () => ({ id: "qa", name: "QA" }) },
    "@/app/lib/email/workspace-invitation": sender,
    "@/app/lib/supabase/server": {
      createClient: async () => ({
        auth: { getUser: async () => ({ data: { user: { id: "qa-owner" } } }) },
        from() {
          const query = {
            select: () => query,
            eq: () => query,
            maybeSingle: async () => ({ data: { id: "membership", role } }),
          }
          return query
        },
        async rpc(name, args) {
          calls.push("persist")
          assert.equal(name, "create_organization_invitation")
          assert.equal(args.p_email, "member@example.invalid")
          assert.equal(args.p_role, "member")
          return persistError ? { error: persistError } : { data: invitationId }
        },
      }),
    },
  })

  const provider = { RESEND_API_KEY: "test-key", RESEND_FROM_EMAIL: "qa@example.invalid" }
  function reset(env) {
    configure({ ...config, ...env })
    calls.length = 0
    persistError = undefined
    role = "owner"
    resend = () => new Response('{"id":"provider-id"}')
    capture = { status: 200, body: '{"ID":"captured-id"}' }
    globalThis.fetch = async (url, options) => {
      calls.push("resend")
      assert.equal(url, "https://api.resend.com/emails")
      assert.equal(options.headers["Idempotency-Key"], `workspace-invitation/${invitationId}`)
      const message = JSON.parse(options.body)
      assert.deepEqual(message.to, ["member@example.invalid"])
      assert.match(message.text, /\/dashboard/)
      assert.doesNotMatch(message.text, new RegExp(invitationId))
      return resend()
    }
  }

  await t.test("owner-only authorization and a failed insert prevent submission", async () => {
    reset(provider)
    role = "admin"
    assert.match((await manageWorkspaceTeam("qa", command)).error, /Only active workspace owners/)
    assert.deepEqual(calls, [])
    role = "owner"
    persistError = { code: "23514", message: "This person already has a workspace membership" }
    assert.match((await manageWorkspaceTeam("qa", command)).error, /already has a membership/)
    assert.deepEqual(calls, ["persist"])
  })

  for (const [name, env, result, expected, transport] of [
    ["missing Resend configuration", {}, null, /Email was not sent/, null],
    ["provider accepted", { ...provider, NODE_ENV: "production", NEXT_PUBLIC_SITE_URL: "https://crm.example.invalid" }, null, /provider accepted/, "resend"],
    ["provider rejects the submission", provider, () => new Response("{}", { status: 422 }), /rejected/, "resend"],
    ["provider idempotency conflict", provider, () => new Response("{}", { status: 409 }), /could not be confirmed/, "resend"],
    ["provider server error", provider, () => new Response("{}", { status: 503 }), /could not be confirmed/, "resend"],
    ["provider network error", provider, () => { throw new Error("connection lost") }, /could not be confirmed/, "resend"],
    ["provider response missing an ID", provider, () => new Response("{}"), /could not be confirmed/, "resend"],
    ["Mailpit capture", { ...provider, WORKSPACE_INVITATION_EMAIL_MODE: "mailpit" }, null, /Mailpit captured/, "mailpit"],
    ["Mailpit disabled in production", { ...provider, WORKSPACE_INVITATION_EMAIL_MODE: "mailpit", NODE_ENV: "production", NEXT_PUBLIC_SITE_URL: "https://crm.example.invalid" }, null, /Email was not sent/, null],
    ["Mailpit disabled on Vercel", { ...provider, WORKSPACE_INVITATION_EMAIL_MODE: "mailpit", VERCEL: "1" }, null, /Email was not sent/, null],
    ["Mailpit requires local Supabase", { ...provider, WORKSPACE_INVITATION_EMAIL_MODE: "mailpit", NEXT_PUBLIC_SUPABASE_URL: "https://db.example.invalid" }, null, /Email was not sent/, null],
    ["Mailpit requires a local app origin", { ...provider, WORKSPACE_INVITATION_EMAIL_MODE: "mailpit", NEXT_PUBLIC_SITE_URL: "https://crm.example.invalid" }, null, /Email was not sent/, null],
    ["unrecognized transport fails closed", { ...provider, WORKSPACE_INVITATION_EMAIL_MODE: "invalid" }, null, /Email was not sent/, null],
  ]) {
    await t.test(name, async () => {
      reset(env)
      if (result) resend = result
      assert.match((await manageWorkspaceTeam("qa", command)).message, expected)
      assert.deepEqual(calls, transport ? ["persist", transport] : ["persist"])
    })
  }

  await t.test("Mailpit redirects and unavailable listeners never fall back to Resend", async () => {
    reset({ ...provider, WORKSPACE_INVITATION_EMAIL_MODE: "mailpit" })
    for (const result of [{ status: 307 }, { error: new Error("no loopback listener") }]) {
      capture = result
      assert.match((await manageWorkspaceTeam("qa", command)).message, /could not be confirmed/)
    }
    assert.deepEqual(calls, ["persist", "mailpit", "persist", "mailpit"])
  })

  await t.test("Mailpit rejects non-fixture recipients before any transport call", async () => {
    reset({ ...provider, WORKSPACE_INVITATION_EMAIL_MODE: "mailpit" })
    const result = await sender.sendWorkspaceInvitationEmail({
      invitationId, workspaceName: "QA", email: "synthetic@another.invalid", role: "member",
    })
    assert.equal(result, "not-sent")
    assert.deepEqual(calls, [])
  })
})
