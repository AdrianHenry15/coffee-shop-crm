# Coffeeshop commercial preview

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

Subscribe the dedicated Stripe test endpoint at `/api/commerce/v1/webhooks/stripe` to `checkout.session.completed` and `checkout.session.expired`. A signed, retrieved test session must match the original storefront reservation, account, operation, order and amount. An expired unpaid session cancels its draft. Replaying the same checkout request can recover the original hosted URL while the session is still open. After Stripe confirms expiry, the same request returns a rejected result. A buyer returning by the configured cancel URL may still have an open session. Stripe card declines can be retried within that session.

My Perks shows matched verified test purchases and recorded checkout expirations after the buyer joins and consents. Expired sessions do not qualify for a claim or download. A merchant can opt into discovery from Rewards. The signed-in directory displays the merchant and current offers with remaining capacity. Discovery does not enroll the consumer. The Rewards workspace shows up to 50 recent purchases that earned points, referrals and redemptions.

Financials lists verified test checkout payments by payment date. Website Manager invoice imports continue to use Stripe invoice IDs. Projected income and expenses can repeat monthly for up to five years. Projected expenses appear separately from actual operating results. Category, status, type and search filters apply to the CSV export.

### Partner server setup

Third Generation Studios, Molly’s Specialty Sweets and Anjin Iso can use the existing scoped product and perks feeds with their own website connection and storefront. Keep the read bearer key in the site’s server environment. Link users to `/perks?merchant=<merchant-slug>` for enrollment. The checkout credential is separate and currently binds a single test organization and storefront per CRM environment. Sites calling checkout must validate their own shopper inputs, issue a stable UUID for each checkout attempt, and preserve it when retrying the same request. A successful API response opens Stripe-hosted test checkout. Use the signed webhook to record payment outcomes.

This milestone still requires dedicated test Stripe credentials and redirects, a signed test webhook endpoint, approved storefront and website scopes, and ready digital assets for end-to-end partner testing. The continuation below covers physical checkout, configured rates and provider reconciliation. Supplier submission remains disabled.

To roll back the application, revert the sprint commit and disable the Stripe expiry event subscription if needed. Preserve provider events, cancelled order history and financial records.

## COFFEE-SPRINT-002 physical checkout and transaction lifecycle

### Activate a US test storefront

1. Create and activate a storefront, publish the Catalog product, and publish an available USD manual or print-on-demand variant. In Commerce → Manage store, configure a flat shipping charge in cents and an explicit tax rate in basis points for each supported destination state or territory. Decide whether each rate taxes shipping. Use these rates only where the business has approved a single applicable rate for the entire destination. The interface does not validate address deliverability or resolve special local tax jurisdictions. Leave unsupported destinations unconfigured. An explicit zero rate is supported and requires the same configuration as any other rate.
2. Set `COMMERCE_CHECKOUT_ORGANIZATION_ID`, `COMMERCE_CHECKOUT_STOREFRONT_ID`, `COMMERCE_CHECKOUT_API_KEY_HASH`, and the dedicated `COMMERCE_STRIPE_TEST_ACCOUNT_ID` and `COMMERCE_STRIPE_TEST_SECRET_KEY`. Configure `COMMERCE_STRIPE_SUCCESS_URL`, `COMMERCE_STRIPE_CANCEL_URL` and `COMMERCE_STRIPE_TEST_WEBHOOK_SECRET`. The account ID must match the account returned by Stripe. Use an HTTPS redirect or localhost in an isolated test.
3. Set `COMMERCE_PAYMENT_ENVIRONMENT=test`, `COMMERCE_STRIPE_ENABLED=true`, `COMMERCE_STRIPE_WEBHOOK_ENABLED=true`, `COMMERCE_CHECKOUT_ENABLED=true`, and `COMMERCE_PHYSICAL_CHECKOUT_ENABLED=true`. Physical checkout stays unavailable without its separate switch. The checkout and webhook reject every non-test environment. Live activation would require a separate approved provider and database release, authenticated live webhook configuration, verified registration and tax rates, and an explicit review of financial and supplier operations before changing the environment. Setting the environment to live now disables both checkout and reconciliation.
4. Configure Stripe to send `checkout.session.completed`, `checkout.session.expired`, `refund.created`, `refund.updated`, and `charge.updated` to `/api/commerce/v1/webhooks/stripe`. Separate Stripe credentials used by SaaS billing. Keep both the checkout bearer credential and all provider keys on the server.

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

For Printify, download the private order preparation JSON. Review the recipient, address, line items and delivery method with the merchant. The file carries the stable fulfillment UUID as `external_id`. Keep it private. The application has no submit or send-to-production action. For optional read-only import of an existing fulfilled Printify order, set `COMMERCE_PRINTIFY_READ_ENABLED=true`, `COMMERCE_PRINTIFY_READ_TOKEN` with order-read access, and `COMMERCE_PRINTIFY_USD_SHOP_ID` to the configured USD shop. The sync verifies the external fulfillment ID and the exact product, variant and quantity. Verified product, shipping and tax costs appear in Financials. A single provider shipment can populate tracking when there is no recorded shipment. For orders returned with multiple shipments, the cost can sync and tracking is handled manually.

### Refunds, fees and rewards

Only retrieved successful Stripe refunds matching the stored payment and dedicated account enter the refund ledger. Partial refunds reduce purchase and referral credits in proportion to the total charge refunded. A full refund cancels unshipped fulfillment and revokes digital entitlements. Existing signed download links expire on their original short lifetime. Spent credits that are later reversed reduce future available points, and the issuance budget remains a lifetime cap. Test charges, verified fees, refunds and Printify costs appear as test transactions. They are excluded from actual operating results. Provider synchronization does not initiate refunds, charge cards, create supplier orders, or change CRM customer associations.

For rollout, apply the migrations to an isolated database and test with synthetic buyer data, mocked provider responses and approved test credentials. To roll back application changes, disable checkout and Printify reads and revert the application code. Disable the refund and fee webhook subscriptions only after reviewing pending event delivery. Retain settlement records, purchase snapshots and original ledger entries.

## COFFEE-INT-001 scoped website test checkout

Each website needs an enabled Catalog website connection and a Commerce website scope for its exact storefront and product brand. Use distinct connections for multiple storefronts owned by the same merchant. The product and perks feed retain the scoped read credential. Checkout needs a separate `commerce_test_` bearer credential and resolves the tenant, storefront, product brand, Stripe account, and return URLs from the database. The checkout endpoint no longer uses the deployment-wide checkout key hash, organization ID, storefront ID, or success and cancellation URL variables. The separate existing Printify reader still uses its configured merchant and shop.

| Website | Storefront slug | Required product brand |
| --- | --- | --- |
| Third Generation Studios | `tgssc-supply-co` | `TGSSC Supply Co.` |
| Molly’s Specialty Sweets | `mollys-specialty-sweets` | `Molly’s Specialty Sweets` |
| Anjin Iso | `anjin-iso` | `Anjin Iso` |

### Provision and revoke a checkout credential

Use an approved operator session in the target test database. Generate a random 32-byte value in the approved secret manager, encode it as 64 lowercase hexadecimal characters, then prefix it with `commerce_test_`. Store only the SHA-256 hash of the complete token in the database. The website server receives the token itself through its environment. Bind the credential to the approved Stripe test account for this merchant. Set the return URLs to that website’s HTTPS `/storefront-checkout/success` and `/storefront-checkout/cancel` pages.

```sql
INSERT INTO private.commerce_website_checkout_keys(
  key_hash, connection_id, organization_id, storefront_id, brand, provider_account_ref, success_url, cancel_url
)
SELECT :token_sha256, connection_id, organization_id, storefront_id, brand,
  :stripe_account_id, :success_url, :cancel_url
FROM private.commerce_website_scopes WHERE connection_id = :verified_website_connection_id;
```

Rotate by provisioning a new scoped credential, updating the site environment, then setting `revoked_at=now()` on the old hash. Disable the Catalog connection to suspend checkout and reads together. Moving or rebranding a website scope invalidates the existing checkout credential, which must be reissued. Managed checkout scope changes do not interrupt reconciliation of already-created Stripe sessions.

### Configure Stripe test accounts and websites

Keep `COMMERCE_PAYMENT_ENVIRONMENT=test`, `COMMERCE_CHECKOUT_ENABLED=true`, `COMMERCE_STRIPE_ENABLED=true` and `COMMERCE_STRIPE_WEBHOOK_ENABLED=true` in the test CRM environment. Enable `COMMERCE_PHYSICAL_CHECKOUT_ENABLED=true` when shipping and tax are configured for the relevant storefronts.

Set `COMMERCE_STRIPE_TEST_ACCOUNTS_JSON` to an object keyed by Stripe account ID. Each entry contains `secretKey` and `webhookSecret`. Use only test secret keys. Register each dedicated webhook at `/api/commerce/v1/webhooks/stripe?account=<acct_id>` and select the events listed in the transaction lifecycle guide. The account selector chooses a configured webhook secret before signature verification. Checkout and reconciliation verify the Stripe account before use. For one shared test account, the existing `COMMERCE_STRIPE_TEST_ACCOUNT_ID`, `COMMERCE_STRIPE_TEST_SECRET_KEY` and `COMMERCE_STRIPE_TEST_WEBHOOK_SECRET` variables remain supported.

Set the website’s `COFFEESHOP_ORIGIN`, `COFFEESHOP_READ_KEY`, `COFFEESHOP_CHECKOUT_KEY` and `COFFEESHOP_TEST_CHECKOUT_ENABLED=true` in the authorized test environment. The reusable TypeScript adapter is vendored identically in the three website repositories. Publish only the products appropriate for each storefront. Keep bakery orders outside the Molly’s merchandise scope and private audio masters outside Anjin’s public Catalog scope. Anjin’s approved previews continue to use its existing public preview origin.
