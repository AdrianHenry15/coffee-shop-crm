import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { createRequire } from "node:module"
import { test } from "node:test"
import { renderToStaticMarkup } from "react-dom/server"
import ts from "typescript"

const requireDependency = createRequire(import.meta.url)

function loadAppModule(file, mocks = {}) {
  const source = readFileSync(new URL(`../app/${file}`, import.meta.url), "utf8")
  const { outputText } = ts.transpileModule(source, {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      jsx: ts.JsxEmit.ReactJSX,
    },
  })
  const output = { exports: {} }
  new Function("require", "module", "exports", outputText)(
    (name) => Object.hasOwn(mocks, name) ? mocks[name] : requireDependency(name),
    output,
    output.exports,
  )
  return output.exports
}

const userId = "synthetic-user"
const alpha = { id: "a", name: "Alpha", slug: "alpha" }
const beta = { id: "b", name: "Beta", slug: "beta" }
const adminLink = /<a(?=[^>]* href="\/admin")[^>]*>/

function fixture({
  platformRole = null,
  workspaceRole = "member",
  signedIn = true,
  lookupError = false,
  pathname = "/org/alpha/dashboard",
} = {}) {
  const platformLookups = []
  const platforms = {
    data: platformRole ? { role: platformRole } : null,
    error: lookupError ? { message: "Fixture lookup failed" } : null,
  }
  const supabase = {
    auth: {
      getUser: async () => ({
        data: { user: signedIn ? { id: userId } : null },
        error: signedIn ? null : { message: "No session" },
      }),
    },
    from(table) {
      if (table === "platform_admins") {
        return {
          select(fields) {
            assert.equal(fields, "role")
            return this
          },
          eq(field, value) {
            assert.equal(field, "user_id")
            assert.equal(value, userId)
            platformLookups.push(value)
            return this
          },
          maybeSingle: async () => platforms,
        }
      }
      assert.equal(table, "organization_members")
      return {
        select: () => ({
          eq: () => ({
            eq: async () => ({
              data: [alpha, beta].map((organization) => ({
                organization_id: organization.id,
                role: workspaceRole,
                organizations: organization,
              })),
            }),
          }),
        }),
      }
    },
  }

  const platformAccess = loadAppModule("lib/platform-admin-access.ts", {
    "server-only": {},
  })
  const sidebar = loadAppModule("components/crm/sidebar.tsx", {
    "next/navigation": { usePathname: () => pathname },
    "./workspace-switcher": { WorkspaceSwitcher: () => null },
    "@/app/auth/actions": { logout: async () => {} },
    "./theme-switcher": { ThemeSwitcher: () => null },
  })
  const shared = {
    "@/app/lib/platform-admin-access": platformAccess,
    "@/app/lib/supabase/server": { createClient: async () => supabase },
  }
  const { default: OrganizationLayout } = loadAppModule("org/[slug]/layout.tsx", {
    ...shared,
    "@/app/components/crm/sidebar": sidebar,
    "@/app/components/crm/ui/crm-toaster": { CRMToaster: () => null },
    "@/app/components/crm/workspace-walkthrough": {
      WorkspaceWalkthrough: () => null,
      WorkspaceWalkthroughWelcome: () => null,
    },
    "@/lib/organizations": {
      getOrganization: async (slug) => [alpha, beta].find((workspace) => workspace.slug === slug),
    },
  })
  const { default: AdminLayout } = loadAppModule("admin/layout.tsx", {
    ...shared,
    "next/navigation": {
      redirect(path) {
        throw new Error(`Redirect to ${path}`)
      },
    },
  })

  return {
    workspace: async (slug) => renderToStaticMarkup(
      await OrganizationLayout({ children: "Workspace", params: Promise.resolve({ slug }) }),
    ),
    admin: async () => renderToStaticMarkup(await AdminLayout({ children: "Admin" })),
    platformLookups,
  }
}

test("platform owners and admins see one global link across workspace switches", async () => {
  for (const platformRole of ["owner", "admin"]) {
    const { workspace, admin } = fixture({ platformRole })
    for (const slug of ["alpha", "beta"]) {
      const markup = await workspace(slug)
      assert.equal(markup.match(/href="\/admin"/g)?.length, 1)
      assert.match(markup, /<span>Administration<\/span>/)
      assert.ok(markup.includes(`href="/org/${slug}/dashboard"`))
    }
    const markup = await admin()
    assert.match(markup.match(adminLink)?.[0] ?? "", /aria-current="location"/)
    assert.equal(markup.includes('href="/admin/administrators"'), platformRole === "owner")
  }
})

test("workspace roles, platform support and lookup errors cannot reveal or open administration", async () => {
  for (const options of [
    { workspaceRole: "owner" },
    { workspaceRole: "admin" },
    { workspaceRole: "member" },
    { platformRole: "support", workspaceRole: "owner" },
    { platformRole: "owner", lookupError: true },
  ]) {
    const { workspace, admin } = fixture(options)
    assert.doesNotMatch(await workspace("alpha"), /href="\/admin"/)
    await assert.rejects(admin, /Redirect to \/dashboard/)
  }
})

test("no authenticated user means no navigation or platform role lookup", async () => {
  const { workspace, admin, platformLookups } = fixture({ signedIn: false })
  await assert.rejects(() => workspace("alpha"), /Authentication required/)
  await assert.rejects(admin, /Redirect to \/login/)
  assert.deepEqual(platformLookups, [])
})

test("the sidebar marks only the administration section as current on its routes", async () => {
  for (const pathname of ["/admin", "/admin/organizations", "/admin-other"]) {
    const { workspace } = fixture({ platformRole: "admin", pathname })
    const markup = await workspace("alpha")
    assert.equal(
      markup.match(adminLink)?.[0].includes('aria-current="page"'),
      pathname !== "/admin-other",
    )
  }
})
