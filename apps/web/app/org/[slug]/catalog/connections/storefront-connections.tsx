"use client"

import { useState, useTransition, type FormEvent } from "react"
import Link from "next/link"
import { useRouter } from "next/navigation"
import type { manageStorefrontConnection } from "./storefront-actions"

export type StorefrontAccess = {
  id: string
  name: string
  enabled: boolean
  storefront: string | null
  activeStorefront: boolean
  brand: string | null
  readEnabled: boolean
  providerAccount: string | null
  checkoutIssued: boolean
  destinations: number
}

type Store = { id: string; name: string; status: string }
type Manage = (connection: string, action: string, form: FormData) => ReturnType<typeof manageStorefrontConnection>

const button = "rounded-lg border border-border px-3 py-2 text-sm font-medium hover:bg-surface-secondary disabled:opacity-50"
const input = "mt-1 w-full rounded-lg border border-border bg-background px-3 py-2 text-sm"

function StorefrontConnection({ connection, stores, checkoutSetup, physicalEnabled, manage, slug }: {
  connection: StorefrontAccess; stores: Store[]; checkoutSetup: string | null; physicalEnabled: boolean; manage: Manage; slug: string
}) {
  const router = useRouter()
  const [pending, run] = useTransition()
  const [notice, setNotice] = useState("")
  const [failed, setFailed] = useState(false)
  const [credential, setCredential] = useState("")
  const [editing, setEditing] = useState(!connection.storefront)

  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (pending || credential) return
    const selected = (event.nativeEvent as SubmitEvent).submitter as HTMLButtonElement | null
    const action = selected?.value
    if (!action) return
    if (action === "configure" && connection.storefront &&
      !window.confirm("Saving the scope replaces its feed key. Changing the storefront or brand also revokes checkout credentials and operator approval.")) return
    if ((action.endsWith("-revoke") || (action === "read-rotate" && connection.readEnabled) ||
      (action === "checkout-rotate" && connection.checkoutIssued)) &&
      !window.confirm("This invalidates the previous website key immediately. Continue?")) return
    const data = new FormData(event.currentTarget)
    setNotice("")
    run(async () => {
      try {
        const result = await manage(connection.id, action, data)
        setFailed(Boolean(result.error))
        setNotice(result.error ?? (result.credential ? "New credential issued." : "Credential revoked."))
        if (result.credential) setCredential(result.credential)
        if (!result.error) {
          setEditing(false)
          router.refresh()
        }
      } catch {
        setFailed(true)
        setNotice("The action could not be confirmed. Refresh and check the credential status before retrying.")
      }
    })
  }

  const storefront = stores.find(store => store.id === connection.storefront)
  const available = connection.enabled && connection.activeStorefront
  const scoped = Boolean(connection.storefront)
  const readStatus = !connection.readEnabled ? "Key needed" : available ? "Configured" : "Paused"
  const checkoutStatus = !connection.checkoutIssued ? "Key needed" : available && !checkoutSetup ? "Configured for test" : "Paused"

  return <article className="space-y-4 rounded-xl border border-border bg-surface p-6">
    <div>
      <h3 className="font-semibold">{connection.name}</h3>
      {scoped && <p className="text-sm text-muted">{storefront?.name ?? "Unavailable storefront"} · {connection.brand}</p>}
    </div>
    {scoped && <dl className="grid gap-3 text-sm sm:grid-cols-3">
      <div><dt className="text-muted">Product and perks feed</dt><dd>{readStatus}</dd></div>
      <div><dt className="text-muted">Stripe checkout</dt><dd>{checkoutStatus}</dd></div>
      <div><dt className="text-muted">Physical checkout</dt><dd>{physicalEnabled ? connection.destinations + " configured destinations" : "Test switch disabled"}</dd></div>
    </dl>}
    {!connection.enabled && <p className="text-sm text-muted">Enable the website connection above before testing access.</p>}
    {scoped && !connection.activeStorefront && <p className="text-sm text-muted">Activate the storefront in Commerce before testing access.</p>}
    {scoped && checkoutSetup && <p className="text-sm text-muted">{checkoutSetup}</p>}
    {scoped && connection.destinations === 0 && <p className="text-sm text-muted">
      Physical products need shipping and tax rules. <Link className="text-primary underline" href={`/org/${slug}/commerce`}>Configure destination rates</Link>
    </p>}
    {stores.length ? <>
      {!editing && <button className={button} type="button" disabled={pending || !!credential} onClick={() => setEditing(true)}>Edit storefront scope</button>}
      {editing && <form onSubmit={submit} className="grid gap-3">
        <label className="text-sm">Storefront<select className={input} name="storefront" required defaultValue={connection.storefront ?? ""}>
          <option value="" disabled>Choose storefront</option>
          {stores.map(store => <option key={store.id} value={store.id}>{store.name}</option>)}
        </select></label>
        <label className="text-sm">Exact published product brand<input className={input} name="brand" required maxLength={200} defaultValue={connection.brand ?? ""} /></label>
        <div className="flex flex-wrap gap-2">
          <button className={button} name="operation" value="configure" disabled={pending || !!credential}>Save scope and issue feed key</button>
          {scoped && <button type="button" className={button} onClick={() => setEditing(false)}>Cancel</button>}
        </div>
      </form>}
      {scoped && <form onSubmit={submit} className="flex flex-wrap gap-2">
        <button className={button} value="read-rotate" disabled={pending || !!credential}>{connection.readEnabled ? "Rotate feed key" : "Issue feed key"}</button>
        {connection.readEnabled && <button className={button} value="read-revoke" disabled={pending || !!credential}>Revoke feed key</button>}
        {connection.providerAccount && <button className={button} value="checkout-rotate" disabled={pending || !!credential}>
          {connection.checkoutIssued ? "Rotate test checkout key" : "Issue test checkout key"}
        </button>}
        {connection.checkoutIssued && <button className={button} value="checkout-revoke" disabled={pending || !!credential}>Revoke test checkout key</button>}
      </form>}
    </> : <Link className="text-sm text-primary underline" href={`/org/${slug}/commerce`}>Create a storefront in Commerce</Link>}
    {notice && <p role={failed ? "alert" : "status"} className={failed ? "text-sm text-destructive" : "text-sm text-primary"}>{notice}</p>}
    {credential && <div className="space-y-2 rounded-lg border border-primary p-3">
      <p className="text-sm">Copy this once into the website server’s {credential.startsWith("commerce_read_") ? "COFFEESHOP_READ_KEY" : "COFFEESHOP_CHECKOUT_KEY"} setting.</p>
      <label className="block text-sm">New credential<textarea className={input} rows={2} readOnly spellCheck={false} value={credential} /></label>
      <button className={button} type="button" onClick={() => setCredential("")}>I’ve saved the key</button>
    </div>}
  </article>
}

export function StorefrontConnections({ connections, stores, setup, physicalEnabled, manage, slug }: {
  connections: StorefrontAccess[]; stores: Store[]; setup: Record<string, string | null>; physicalEnabled: boolean; manage: Manage; slug: string
}) {
  return <section className="space-y-4" aria-labelledby="storefront-access" data-tour="storefront-connection">
    <h2 id="storefront-access" className="font-mono text-xl font-semibold">Storefront access</h2>
    <p className="text-sm text-muted">Connect each site to one storefront and brand. The feed key and Stripe test checkout key have separate permissions.</p>
    {!connections.length && <p className="text-sm text-muted">Add a website connection above to create its storefront scope.</p>}
    {connections.map(connection => <StorefrontConnection key={connection.id} connection={connection} stores={stores}
      checkoutSetup={setup[connection.id]} physicalEnabled={physicalEnabled} manage={manage} slug={slug} />)}
  </section>
}
