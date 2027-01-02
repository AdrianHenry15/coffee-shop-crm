# Coffeeshop commercial preview

For current account setup, credential management and launch gates, use the [commercial activation runbook](commercial-activation.md).

## Local startup

Use Node 24 and pnpm 12.3.4. From the repository root run `pnpm install --frozen-lockfile`. Reuse the local Supabase project on API port 54421 and database port 54422. If it is stopped, run `pnpm db:start`. Run `pnpm exec supabase migration up --local`. A fresh start loads the synthetic seed. Avoid resetting an existing database.

Configure the web process with the local URL `http://127.0.0.1:54421`, the local publishable and service role keys from `pnpm exec supabase status`, and `NEXT_PUBLIC_SITE_URL=http://localhost:3000`. Use the variable names in the static checks workflow. Keep keys local and use inert Stripe and email values. Leave Commerce payment and delivery switches disabled. Run `pnpm --filter web dev` and open http://localhost:3000. Use a test account and local Mailpit on port 54424 for email confirmation.

## Commerce

An owner or administrator can create a storefront, activate it and add a published Catalog product. Add draft variants with the exact brand used by the website connection. Enter prices in USD cents. Map a supplier before publishing print-on-demand variants. Digital variants require a ready asset. Activate a storefront and explicitly publish the product to make eligible variants available to its scoped feed.

The shipment simulation is separate from physical Stripe test checkout. Verified orders show their payment and fulfillment history. Linking a CRM customer is optional.

The existing digital checkout uses test-mode Stripe and signed payment events. Downloads require a confirmed order, verified buyer email, active merchant consent, a valid entitlement and the delivery switch. Keep these integrations disabled until approved.

## Rewards and perks

Create a program in Rewards. The lifetime issuance limit includes referrals. Points have no cash value. Changes to expiry apply to future credits. Offer dates use the database calendar. Set the point cost to zero for a free offer. Each member can redeem an offer once.

Consumers can sign up and open My perks at `/perks`. Enter the merchant slug, optionally include a referral code and consent to matching purchases by verified email. Claim points for confirmed test purchases. Withdraw consent to stop purchase access. Referral bonuses require an eligible first claim.

Upload a JPEG, PNG or WebP receipt up to 4 MiB. Enter the merchant, date and cents, then open the receipt to correct its details. The same image or matching merchant, date and amount is rejected. Receipts do not issue points.

Participating websites can request `GET /api/commerce/v1/perks` from their server using their existing scoped Commerce read bearer key. The response contains the merchant slug and available offers. Keep the key on the server. Direct consumers to My perks for consent and redemption.

## Financials

Choose a date range of up to 367 inclusive days. Record income, expenses, supplier costs, fees, refunds or transfers with a unique reference. Use projected income with an end date for a monthly forecast. Export the filtered transactions as CSV in cents.

The report reads Website Manager Stripe invoice history by invoice ID. Test invoices and confirmed test Commerce orders appear in history only. Avoid manually entering the same invoice. Gross estimates subtract refunds and supplier costs from actual revenue. Net estimates also subtract fees and operating expenses. These are internal estimates for planning.

## Release notes

COFFEE-SPRINT-001 adds the Coffeeshop brand, storefront administration, physical previews, consumer perks, private receipts and financial reporting. All five migrations require review before release. Remaining work includes physical payment and tax integration, supplier execution, asset provisioning, automatic receipt extraction, processor fee and refund imports, and end-to-end browser verification.

Review tenant and entitlement policies, receipt retention, consumer consent and partner configuration before release. For rollback, revert the application changes and disable access to the new RPCs. Preserve the ledger and private storage for review before any database cleanup.

## COFFEE-SPRINT-002 integration milestone

Register the dedicated Stripe test endpoint using the [activation runbook](commercial-activation.md). A signed, retrieved test session must match the original storefront reservation, account, operation, order and amount. An expired unpaid session cancels its draft. Replaying the same checkout request can recover the original hosted URL while the session is still open. After Stripe confirms expiry, the same request returns a rejected result. A buyer returning by the configured cancel URL may still have an open session. Stripe card declines can be retried within that session.

My Perks shows matched verified test purchases and recorded checkout expirations after the buyer joins and consents. Expired sessions do not qualify for a claim or download. A merchant can opt into discovery from Rewards. The signed-in directory displays the merchant and current offers with remaining capacity. Discovery does not enroll the consumer. The Rewards workspace shows up to 50 recent purchases that earned points, referrals and redemptions.

Financials lists verified test checkout payments by payment date. Website Manager invoice imports continue to use Stripe invoice IDs. Projected income and expenses can repeat monthly for up to five years. Projected expenses appear separately from actual operating results. Category, status, type and search filters apply to the CSV export.

## Physical checkout and the transaction lifecycle

The [activation runbook](commercial-activation.md) covers provider configuration, website scopes, shipping rates and rollout.

### Partner checkout contract

Use one scoped server connection per CRM environment. Third Generation Studios, Molly’s Specialty Sweets and Anjin Iso can use the same flow with separately configured storefront scopes. Send JSON to `POST /api/commerce/v1/checkout`. Digital checkout retains the existing four fields. For a physical quote send:

```json
{
  "variantId": "11111111-1111-4111-8111-111111111111",
  "quantity": 1,
  "customerEmail": "buyer@example.invalid",
  "idempotencyKey": "22222222-2222-4222-8222-222222222222",
  "address": {
    "name": "Test Buyer",
    "line1": "1 Test Street",
    "line2": "",
    "city": "Test City",
    "region": "CA",
    "postalCode": "90001",
    "country": "US"
  },
  "quoteOnly": true
}
```

Present `quote.subtotalCents`, `quote.shippingCents`, `quote.taxCents` and `quote.totalCents` for acceptance. Remove `quoteOnly` and send the accepted `quote` object with the same address and attempt UUID. A changed amount returns HTTP 409 with `status: "quote_changed"` and a fresh quote. Obtain acceptance again before submitting. HTTP 422 with `status: "destination_unavailable"` means shipping and tax have not been configured for that destination. The server resolves the current published price, currency, rates, tenant scope and availability before reservation. Retrying an already reserved physical attempt requires the same normalized address and accepted quote. Redirect only to the returned Stripe-hosted URL. Await the verified webhook for payment confirmation.

### Fulfillment and Printify integration

Add an active Printify shop using its numeric shop ID. Map the published or draft print-on-demand variant to the Printify product ID and numeric variant ID. Supply unit cost in USD for the estimate shown in the preparation file. Confirmed test payments create a pending physical fulfillment with the mapping and address from checkout. Open Orders & fulfillment to record carrier, tracking and delivery. The consumer sees order and shipment status only after consenting to purchases matched to their verified email.

For Printify, download the private order preparation JSON. Review the recipient, address, line items and delivery method. The stable fulfillment UUID is the export’s `external_id`. The read-only sync verifies that ID and the exact product, variant and quantity before importing supplier costs and any supported shipment tracking. Provider credentials and activation settings are in the [activation runbook](commercial-activation.md).

### Refunds, fees and rewards

Only retrieved successful Stripe refunds matching the stored payment and dedicated account enter the refund ledger. Partial refunds reduce purchase and referral credits in proportion to the total charge refunded. A full refund cancels unshipped fulfillment and revokes digital entitlements. Existing signed download links expire on their original short lifetime. Spent credits that are later reversed reduce future available points, and the issuance budget remains a lifetime cap. Test charges, verified fees, refunds and Printify costs appear as test transactions. They are excluded from actual operating results. Provider synchronization does not initiate refunds, charge cards, create supplier orders, or change CRM customer associations.

For rollout, apply the migrations to an isolated database and test with synthetic buyer data, mocked provider responses and approved test credentials. To roll back application changes, disable checkout and Printify reads and revert the application code. Disable the refund and fee webhook subscriptions only after reviewing pending event delivery. Retain settlement records, purchase snapshots and original ledger entries.

## Scoped website test checkout

Each website has its own storefront scope and separate feed and test checkout credentials. Configure, rotate or revoke access under Catalog → Website connections → Storefront access. Account approval, provider environment variables and partner rollout steps are maintained in the [commercial activation runbook](commercial-activation.md).
