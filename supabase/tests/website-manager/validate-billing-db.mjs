import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { createRequire } from "node:module"
import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs"
import { join, resolve } from "node:path"
import { setTimeout as delay } from "node:timers/promises"
import { withCheckoutWebhooks } from "./checkout-webhook-fixture.mjs"

const [crmPath, postgresPath, pgModulePath, migrationPath, compatibilityPath, websiteManagerPath] = process.argv.slice(2)
assert.ok(crmPath && postgresPath && pgModulePath && migrationPath,
  "Usage: node validate-billing-db.mjs CRM_CHECKOUT POSTGRES_17_BIN PG_MODULE_DIR LIFECYCLE_MIGRATION [COMPATIBILITY_MIGRATION WEBSITE_MANAGER_CHECKOUT]")
assert.equal(Boolean(compatibilityPath), Boolean(websiteManagerPath), "Supply both compatibility inputs together")
const crm = resolve(crmPath)
const binaries = resolve(postgresPath)
const require = createRequire(import.meta.url)
const { Pool } = require(resolve(pgModulePath))
const expectedRevision = "b3d9e44b67a01f60d2073dc9eeb28fc235c3d3ec"
execFileSync("git", ["-C", crm, "cat-file", "-e", `${expectedRevision}^{commit}`])
assert.match(execFileSync(join(binaries, "postgres"), ["--version"], { encoding: "utf8" }),
  /PostgreSQL\) 17\./)

const migrations = [
  "20261009150953_create_core_tenant_tables.sql",
  "20261010132138_organization_timezone.sql",
  "20261113213107_create_website_manager.sql",
  "20261115202838_wm_website_billing.sql",
  "20261126194437_wm_maintenance_payment_records.sql",
  "20261126200504_wm_stripe_checkout_attempts.sql",
  "20261126202518_wm_verified_stripe_accounts.sql",
  "20261126202519_wm_stripe_invoice_history.sql",
  "20261127150609_wm_stripe_enrollment_approvals.sql",
  "20261127151516_wm_approved_client_checkout.sql",
  "20261127165900_wm_generate_external_billing_periods.sql",
]
function source(path) {
  return execFileSync("git", ["-C", crm, "show", `${expectedRevision}:${path}`], { encoding: "utf8" })
}

const fixtures = JSON.parse(source("supabase/fixtures/website-manager.json"))

const manager = "10000000-0000-4000-8000-000000000001"
const owner = "10000000-0000-4000-8000-000000000002"
const eckert = "10000000-0000-4000-8000-000000000003"
const unrelated = "10000000-0000-4000-8000-000000000004"
const brite = "10000000-0000-4000-8000-000000000005"
const site = "20000000-0000-4000-8000-000000000001"
const other = "20000000-0000-4000-8000-000000000002"
const revocable = "20000000-0000-4000-8000-000000000003"
const attemptId = "30000000-0000-4000-8000-000000000001"
const secondId = "30000000-0000-4000-8000-000000000002"

const directory = mkdtempSync("/tmp/eck-billing-pg-")
const data = join(directory, "data")
let pool
let passed = 0

async function check(label, test) {
  await test()
  passed++
  console.log(`PASS ${passed} · ${label}`)
}

const run = (binary, args) =>
  execFileSync(join(binaries, binary), args, { encoding: "utf8", timeout: 20_000 })

async function as(role, user, task) {
  const client = await pool.connect()
  try {
    await client.query("begin")
    await client.query(`set local role ${role}`)
    await client.query("select set_config('request.jwt.claim.sub', $1, true)", [user ?? ""])
    const result = await task(client)
    await client.query("commit")
    return result
  } catch (error) {
    await client.query("rollback")
    throw error
  } finally {
    client.release()
  }
}

async function scalar(db, sql, parameters = []) {
  return (await db.query(sql, parameters)).rows[0].value
}

const rpc = (db, name, args = []) => scalar(
  db, `select public.${name}(${args.map((_, i) => `$${i + 1}`).join(", ")}) as value`, args)
const service = (fn, params) => as("service_role", null, db => rpc(db, fn, params))
const approve = (who, args) =>
  as("authenticated", who, db => rpc(db, "wm_save_stripe_enrollment_approval", args))
const rejects = (work, code) => assert.rejects(work, error => error.code === code)

function reserveParams(id, website, user, approval, overrides = {}) {
  const price = "price_wm_fixture"
  const start = Math.floor(Date.parse(approval.first_charge_at) / 1000)
  const metadata = {
    source: "tgs_website_manager", website_id: website, billing_user_id: user,
    checkout_attempt_id: id,
  }
  const body = {
    mode: "subscription", client_reference_id: id, metadata,
    line_items: [{ price, quantity: 1 }],
    subscription_data: { trial_end: start, metadata },
  }
  const options = { price, amount: 10000, version: approval.updated_at, livemode: true, ...overrides }
  return [id, website, user, options.livemode, options.price, options.amount, "usd",
    options.version, JSON.stringify(body)]
}

try {
  run("initdb", ["-D", data, "-U", "eck_fixture", "--auth=trust", "--no-locale", "--encoding=UTF8"])
  run("pg_ctl", ["-D", data, "-l", join(directory, "server.log"), "-w", "start",
    "-o", `-c listen_addresses='' -c unix_socket_directories=${directory} -c timezone=UTC -c statement_timeout=8000`])

  // An explicit private Unix socket prevents reuse of environment connection settings.
  pool = new Pool({ host: directory, port: 5432, user: "eck_fixture", database: "postgres", ssl: false })
  await pool.query(`
    create role anon;
    create role authenticated;
    create role service_role bypassrls;
    create schema auth;
    create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb);
    create function auth.uid() returns uuid language sql stable
      as 'select nullif(current_setting(''request.jwt.claim.sub'', true), '''')::uuid';
    grant usage on schema auth to anon, authenticated, service_role;
  `)
  for (const file of migrations) {
    await pool.query(source(`supabase/migrations/${file}`))
  }

  const tgs = "40000000-0000-4000-8000-000000000001"
  const separate = "40000000-0000-4000-8000-000000000002"
  await pool.query(`insert into public.organizations (id, name, slug, timezone)
    values ($1,$2,$3,'America/New_York'),($4,'Other synthetic tenant','other-synthetic','UTC')`,
  [tgs, fixtures.organization.name, fixtures.organization.slug, separate])
  for (const [id, key] of [[manager, "tgs"], [eckert, "eckert-golf"],
    [unrelated, "molly-specialty-sweets"], [brite, "brite"], [owner, "molly-specialty-sweets"]]) {
    const fixture = fixtures.websites.find(row => row.key === key)
    assert.ok(fixture.accountEmail.endsWith("@example.test"))
    const email = id === owner ? `owner+${fixture.accountEmail}` : fixture.accountEmail
    await pool.query("insert into auth.users values ($1,$2,$3)", [id, email, { full_name: fixture.name }])
  }
  await pool.query(`insert into public.organization_members (organization_id,user_id,role)
    values ($1,$2,'owner'),($3,$4,'admin')`, [tgs, manager, separate, owner])
  for (const [id, org, key, user] of [[site, tgs, "eckert-golf", eckert],
    [other, separate, "molly-specialty-sweets", unrelated], [revocable, tgs, "brite", brite]]) {
    const { name } = fixtures.websites.find(row => row.key === key)
    await pool.query(`insert into public.wm_websites (id, organization_id, name, site_url, monthly_allowance_minutes)
      values ($1,$2,$3,$4,60)`, [id, org, name, `https://${key}.example.test`])
    await pool.query("insert into public.wm_website_members values ($1,$2)", [id, user])
    await pool.query(`insert into public.wm_maintenance_plans (website_id,name,monthly_amount_cents,starts_on)
      values ($1,'Synthetic maintenance',10000,'2026-01-01')`, [id])
  }
  const dates = (await pool.query(`
    select (date_trunc('month',now() at time zone 'America/New_York') - interval '1 month')::date::text as prior,
           date_trunc('month',now() at time zone 'America/New_York')::date::text as current,
           (date_trunc('month',now() at time zone 'America/New_York') + interval '2 months')::date::text as future
  `)).rows[0]
  const priorOpen = {
    id: "30000000-0000-4000-8000-000000000010", website: site, user: eckert,
    session: "cs_legacy_open", customer: "cus_legacy_open", subscription: "sub_legacy_open",
  }
  const priorBound = {
    id: "30000000-0000-4000-8000-000000000011", website: other, user: unrelated,
    session: "cs_legacy_bound", customer: "cus_legacy_bound", subscription: "sub_legacy_bound",
  }
  if (compatibilityPath) {
    for (const [attempt, operator] of [[priorOpen, manager], [priorBound, owner]]) {
      const oldApproval = await approve(operator, [attempt.website, attempt.user, dates.future,
        "manual", null, false, true, null])
      await service("wm_reserve_approved_checkout",
        reserveParams(attempt.id, attempt.website, attempt.user, oldApproval, { livemode: false }))
      await pool.query("update public.wm_stripe_checkout_attempts set stripe_session_id=$2, status='open' where id=$1",
        [attempt.id, attempt.session])
      // The original ten groups seed their own approvals.
      await pool.query("delete from public.wm_stripe_enrollment_approvals where website_id=$1", [attempt.website])
    }
    await service("wm_bind_stripe_checkout",
      [priorBound.id, priorBound.session, priorBound.customer, priorBound.subscription, false])
  }

  await pool.query(readFileSync(resolve(migrationPath), "utf8"))
  if (compatibilityPath) await pool.query(readFileSync(resolve(compatibilityPath), "utf8"))

  const fixturePeriod = "50000000-0000-4000-8000-000000000001"
  await pool.query(`insert into public.wm_maintenance_billing_periods
    (id,website_id,report_month,due_on,amount_due_cents) values ($1,$2,$3,$3,10000)`,
  [fixturePeriod, site, dates.prior])
  await pool.query(`insert into public.wm_maintenance_payments
    (id,billing_period_id,kind,amount_cents,source,paid_on)
    values ('50000000-0000-4000-8000-000000000002',$1,'payment',10000,'square',$2)`,
  [fixturePeriod, dates.prior])

  await check("Six RPC grants, definer search paths and write boundaries", async () => {
    const names = [
      "wm_website_billing_candidates", "wm_save_stripe_enrollment_approval",
      "wm_reserve_approved_checkout", "wm_finalize_stripe_checkout",
      "wm_sync_stripe_invoice", "wm_generate_external_billing_periods",
    ]
    const rows = (await pool.query(`
      select proname, prosecdef, proconfig,
             has_function_privilege('anon', p.oid, 'execute') as anon_can,
             has_function_privilege('authenticated', p.oid, 'execute') as user_can,
             has_function_privilege('service_role', p.oid, 'execute') as service_can
      from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and proname=any($1)
    `, [names])).rows
    assert.equal(rows.length, 6)
    for (const row of rows) {
      assert.equal(row.prosecdef, true)
      assert.deepEqual(row.proconfig, ['search_path=""'])
      assert.equal(row.anon_can, false)
      assert.equal(row.user_can, names.slice(0, 2).includes(row.proname))
      if (!row.user_can) assert.equal(row.service_can, true)
    }
    await rejects(as("authenticated", manager, db => db.query(
      "update public.wm_stripe_enrollment_approvals set approved=true")), "42501")
    await rejects(as("authenticated", manager, db => db.query(
      "select * from public.wm_stripe_checkout_attempts")), "42501")
  })

  await check("Billing candidates and approvals honor site and manager scope", async () => {
    const list = async (who, website) => as("authenticated", who, db => db.query(
      "select user_id from public.wm_website_billing_candidates($1)", [website]))
    assert.deepEqual((await list(manager, site)).rows, [{ user_id: eckert }])
    await rejects(list(manager, other), "42501")
    await rejects(list(eckert, site), "42501")
    await rejects(approve(unrelated, [site, eckert, dates.future, "manual", null, false, true, null]), "42501")
    await rejects(approve(manager, [site, unrelated, dates.future, "manual", null, false, true, null]), "22023")
  })

  let approval
  await check("Square evidence, coverage, version checks and local-midnight conversion", async () => {
    const args = [site, eckert, "2027-01-01", "square", "2026-12-31", true, true, null]
    await rejects(approve(manager, args.map((v, i) => i === 5 ? false : v)), "22023")
    await rejects(approve(manager, args.map((v, i) => i === 4 ? "2027-01-01" : v)), "22023")
    const january = await approve(manager, args)
    assert.equal(new Date(january.first_charge_at).toISOString(), "2027-01-01T05:00:00.000Z")
    await rejects(approve(manager, args), "40001")
    const april = await approve(manager, [site, eckert, "2027-04-01", "manual",
      null, false, true, january.updated_at])
    assert.equal(new Date(april.first_charge_at).toISOString(), "2027-04-01T04:00:00.000Z")
    approval = await approve(manager, [site, eckert, dates.future, "manual", null, false, true, april.updated_at])
  })

  const reserve = params => service("wm_reserve_approved_checkout", params)
  const primary = reserveParams(attemptId, site, eckert, approval)
  await check("Reservation rejects stale, mismatched and cutoff requests", async () => {
    await rejects(reserve(reserveParams(attemptId, site, eckert, approval, { amount: 9999 })), "40001")
    await rejects(reserve(reserveParams(attemptId, site, eckert, approval,
      { version: "2000-01-01T00:00:00Z" })), "40001")
    await rejects(reserve(reserveParams(attemptId, site, eckert, approval,
      { price: "price_other_fixture" })), "23514")
    await rejects(as("eck_fixture", null, async db => {
      await db.query(`update public.wm_stripe_enrollment_approvals
        set first_charge_at=now()+interval '48 hours' where website_id=$1`, [site])
      await db.query("set local role service_role")
      return rpc(db, "wm_reserve_approved_checkout", primary)
    }), "22023")
    assert.equal(await scalar(pool, "select count(*)::int value from public.wm_stripe_checkout_attempts where stripe_livemode"), 0)
  })

  await check("Two PostgreSQL sessions serialize reservation to the same attempt", async () => {
    let competing
    await as("service_role", null, async first => {
      const result = await rpc(first, "wm_reserve_approved_checkout", primary)
      assert.equal(result.id, attemptId)
      competing = as("service_role", null, async second => {
        await second.query("set local application_name='eck-fixture-concurrent'")
        return rpc(second, "wm_reserve_approved_checkout",
          reserveParams(secondId, site, eckert, approval))
      })
      let blocked = false
      for (let i = 0; i < 100 && !blocked; i++) {
        blocked = await scalar(pool, `select exists(select from pg_stat_activity
          where application_name='eck-fixture-concurrent' and wait_event_type='Lock') as value`)
        if (!blocked) await delay(10)
      }
      assert.equal(blocked, true)
    })
    assert.equal((await competing).id, attemptId)
    assert.equal(await scalar(pool, "select count(*)::int value from public.wm_stripe_checkout_attempts where stripe_livemode"), 1)
  })

  const bound = [attemptId, "cs_wm_fixture", "cus_wm_fixture", "sub_wm_fixture", true]
  const bind = params => service("wm_finalize_stripe_checkout", params)
  await check("Binding checks mode and ownership, retains one replay-safe association", async () => {
    await rejects(bind([...bound.slice(0, 4), false]), "23514")
    assert.equal(await bind(bound), "bound")
    assert.equal(await bind(bound), "bound")
    await rejects(bind([attemptId, bound[1], "cus_other_fixture", bound[3], true]), "23505")
    const record = (await pool.query("select * from public.wm_stripe_website_accounts where website_id=$1", [site])).rows[0]
    assert.deepEqual([record.billing_user_id, record.stripe_customer_id, record.stripe_subscription_id],
      [eckert, bound[2], bound[3]])
    await rejects(reserve(primary), "23505")
  })

  const sync = params => service("wm_sync_stripe_invoice", params)
  await check("Invoice RPC validates ownership, preserves zero-charge and paid state, and deduplicates", async () => {
    const zero = {
      stripe_invoice_id: "in_trial_fixture", website_id: site, stripe_livemode: true,
      stripe_subscription_id: bound[3], stripe_customer_id: bound[2], currency: "usd", status: "paid",
      amount_due_cents: 0, amount_paid_cents: 0, amount_remaining_cents: 0,
      service_period_start: "2026-12-23T00:00:00Z", service_period_end: "2027-01-01T05:00:00Z",
    }
    await rejects(sync(["evt_wrong", "invoice.paid", 1, { ...zero, website_id: other }]), "23514")
    assert.equal(await sync(["evt_trial", "invoice.paid", 2, zero]), true)
    assert.equal(await sync(["evt_trial", "invoice.paid", 2, zero]), false)
    const renewal = { ...zero, stripe_invoice_id: "in_renewal_fixture", amount_due_cents: 10000,
      amount_paid_cents: 10000, service_period_start: zero.service_period_end,
      service_period_end: "2027-02-01T05:00:00Z" }
    assert.equal(await sync(["evt_paid", "invoice.paid", 4, renewal]), true)
    assert.equal(await sync(["evt_late", "invoice.payment_failed", 3,
      { ...renewal, status: "open", amount_paid_cents: 0, amount_remaining_cents: 10000 }]), false)
    const list = who => as("authenticated", who, db => db.query(
      "select status,amount_paid_cents::int from public.wm_stripe_invoices order by amount_paid_cents"))
    assert.deepEqual((await list(eckert)).rows,
      [{ status: "paid", amount_paid_cents: 0 }, { status: "paid", amount_paid_cents: 10000 }])
    assert.equal((await list(unrelated)).rowCount, 0)
  })

  await check("External generator retains Square history and suppresses duplicate Stripe-period balances", async () => {
    await approve(owner, [other, unrelated, dates.current, "manual", null, false, true, null])
    assert.equal(await service("wm_generate_external_billing_periods"), 1)
    assert.equal(await service("wm_generate_external_billing_periods"), 0)
    const rows = (await pool.query(`select website_id from public.wm_maintenance_billing_periods
      where report_month=$1`, [dates.current])).rows
    assert.deepEqual(rows, [{ website_id: revocable }])
    assert.equal(await scalar(pool, `select count(*)::int value from public.wm_maintenance_payments
      where billing_period_id=$1 and source='square'`, [fixturePeriod]), 1)
  })

  await check("Revocation wins: completion is quarantined, replay is stable, and reapproval cannot release it", async () => {
    const active = await approve(manager, [revocable, brite, dates.future, "manual",
      null, false, true, null])
    const pending = reserveParams(secondId, revocable, brite, active, { livemode: false })
    assert.equal((await reserve(pending)).id, secondId)
    await pool.query(`update public.wm_stripe_checkout_attempts
      set stripe_session_id='cs_revoked_fixture', status='open' where id=$1`, [secondId])
    let completion
    let revoked
    await as("authenticated", manager, async db => {
      revoked = await rpc(db, "wm_save_stripe_enrollment_approval",
        [revocable, brite, dates.future, "manual", null, false, false, active.updated_at])
      completion = as("service_role", null, async second => {
        await second.query("set local application_name='eck-fixture-revocation'")
        return rpc(second, "wm_finalize_stripe_checkout",
          [secondId, "cs_revoked_fixture", "cus_revoked_fixture", "sub_revoked_fixture", false])
      })
      let blocked = false
      for (let i = 0; i < 100 && !blocked; i++) {
        blocked = await scalar(pool, `select exists(select from pg_stat_activity
          where application_name='eck-fixture-revocation' and wait_event_type='Lock') as value`)
        if (!blocked) await delay(10)
      }
      assert.equal(blocked, true)
    })
    assert.equal(await completion, "reconciliation_required")
    const result = [secondId, "cs_revoked_fixture", "cus_revoked_fixture", "sub_revoked_fixture", false]
    assert.equal(await bind(result), "reconciliation_required")
    await rejects(bind([secondId, result[1], "cus_other_fixture", result[3], false]), "23514")
    assert.equal(await scalar(pool, `select count(*)::int value from public.wm_stripe_website_accounts
      where website_id=$1 and stripe_livemode=false`, [revocable]), 0)
    const renewed = await approve(manager, [revocable, brite, dates.future,
      "manual", null, false, true, revoked.updated_at])
    await rejects(reserve(reserveParams(secondId, revocable, brite, renewed, { livemode: false })), "40001")
    assert.equal(await scalar(pool, `select reconciliation_subscription_id as value
      from public.wm_stripe_checkout_attempts where id=$1`, [secondId]), "sub_revoked_fixture")
  })

  await check("Membership removal and re-addition leave an existing Checkout unauthorized", async () => {
    const approval = (await pool.query("select to_jsonb(a) as data from public.wm_stripe_enrollment_approvals a where website_id=$1", [other])).rows[0].data
    const future = await approve(owner, [other, unrelated, dates.future, "manual", null, false, true, approval.updated_at])
    const id = "30000000-0000-4000-8000-000000000003"
    const params = reserveParams(id, other, unrelated, future)
    assert.equal((await reserve(params)).id, id)
    await pool.query("delete from public.wm_website_members where website_id=$1 and user_id=$2", [other, unrelated])
    await pool.query("insert into public.wm_website_members (website_id,user_id) values ($1,$2)", [other, unrelated])
    assert.equal(await scalar(pool, "select authorized value from public.wm_checkout_authorization where id=$1", [id]), false)
    const replacement = "30000000-0000-4000-8000-000000000004"
    await rejects(reserve(reserveParams(replacement, other, unrelated, future)), "40001")
    assert.equal(await bind([id, "cs_member_fixture", "cus_member_fixture", "sub_member_fixture", true]), "reconciliation_required")
    assert.equal(await scalar(pool, "select has_function_privilege('service_role','public.wm_bind_stripe_checkout_internal(uuid,text,text,text,boolean)','EXECUTE') value"), false)
    await pool.query("delete from public.wm_website_members where website_id=$1 and user_id=$2", [site, eckert])
    assert.equal(await bind(bound), "bound")
  })

  if (compatibilityPath) {
    const legacyBind = "public.wm_bind_stripe_checkout(uuid,text,text,text,boolean)"
    await check("Compatibility privileges preserve the legacy signature and hide the internal bind", async () => {
      for (const [role, expected] of [["anon", false], ["authenticated", false], ["service_role", true]]) {
        assert.equal(await scalar(pool, "select has_function_privilege($1,$2,'EXECUTE') value",
          [role, legacyBind]), expected)
      }
      assert.equal(await scalar(pool, `select has_function_privilege(
        'service_role','public.wm_bind_stripe_checkout_internal(uuid,text,text,text,boolean)','EXECUTE') value`), false)
    })

    await withCheckoutWebhooks(resolve(websiteManagerPath), directory,
      task => as("service_role", null, task), async deliver => {
        await check("Published legacy app handles SQL NULL as retryable while preserving the exception", async () => {
          assert.equal(await scalar(pool, "select approval_version value from public.wm_stripe_checkout_attempts where id=$1",
            [priorOpen.id]), null)
          assert.equal(await scalar(pool, "select authorized value from public.wm_checkout_authorization where id=$1",
            [priorOpen.id]), false)
          const first = await deliver("legacy", priorOpen)
          assert.equal(first.status, 500)
          assert.equal(await first.text(), "Could not process billing event.")
          const row = () => scalar(pool, `select to_jsonb(a) value from public.wm_stripe_checkout_attempts a where id=$1`,
            [priorOpen.id])
          const tracked = await row()
          assert.equal(tracked.reconciliation_subscription_id, priorOpen.subscription)
          assert.ok(tracked.reconciliation_required_at)
          assert.equal((await deliver("legacy", priorOpen)).status, 500)
          assert.equal((await deliver("current", priorOpen)).status, 200)
          assert.deepEqual(await row(), tracked)
          assert.equal(await scalar(pool, "select count(*)::int value from public.wm_stripe_website_accounts where checkout_attempt_id=$1",
            [priorOpen.id]), 0)
        })

        await check("Both applications preserve the historical pre-snapshot verified binding", async () => {
          assert.equal((await deliver("legacy", priorBound)).status, 200)
          assert.equal((await deliver("current", priorBound)).status, 200)
          assert.equal(await scalar(pool, "select stripe_subscription_id value from public.wm_stripe_website_accounts where checkout_attempt_id=$1",
            [priorBound.id]), priorBound.subscription)
          assert.equal((await deliver("legacy", { ...priorBound, customer: "cus_conflict" })).status, 500)
          assert.equal(await scalar(pool, "select stripe_customer_id value from public.wm_stripe_website_accounts where checkout_attempt_id=$1",
            [priorBound.id]), priorBound.customer)
        })

        await check("New and legacy webhook handlers both bind newly authorized snapshots against the candidate", async () => {
          // Reserve under the candidate schema using two fresh synthetic sites.
          for (const [i, version] of ["current", "legacy"].entries()) {
            const suffix = String(i + 20).padStart(12, "0")
            const next = {
              id: `30000000-0000-4000-8000-${suffix}`,
              website: `20000000-0000-4000-8000-${suffix}`,
              user: eckert, session: `cs_${version}`, customer: `cus_${version}`,
              subscription: `sub_${version}`,
            }
            await pool.query(`insert into public.wm_websites (id,organization_id,name,site_url,monthly_allowance_minutes)
              values ($1,$2,'Compatibility fixture',$3,60)`, [next.website, tgs, `https://${version}.example.test`])
            await pool.query("insert into public.wm_website_members (website_id,user_id) values ($1,$2)", [next.website, next.user])
            await pool.query(`insert into public.wm_maintenance_plans (website_id,name,monthly_amount_cents,starts_on)
              values ($1,'Synthetic maintenance',10000,'2026-01-01')`, [next.website])
            const active = await approve(manager, [next.website, next.user, dates.future, "manual", null, false, true, null])
            await reserve(reserveParams(next.id, next.website, next.user, active, { livemode: false }))
            assert.equal((await deliver(version, next)).status, 200)
            assert.equal(await scalar(pool, "select stripe_subscription_id value from public.wm_stripe_website_accounts where checkout_attempt_id=$1",
              [next.id]), next.subscription)
          }
        })
      })
  }

  console.log(`RESULT ${passed}/${compatibilityPath ? 14 : 10} groups passed.`)
} finally {
  try {
    if (pool) await pool.end()
    if (existsSync(join(data, "postmaster.pid"))) {
      run("pg_ctl", ["-D", data, "-m", "fast", "-w", "stop"])
    }
  } finally {
    rmSync(directory, { recursive: true, force: true })
  }
}
