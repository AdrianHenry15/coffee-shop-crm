# Coffeeshop commercial activation runbook

COFFEE-INT-002 uses the existing CRM database, catalog, Website Manager billing and order ledgers. The configured purchase flow runs in Stripe test mode. Printify access covers preparation and read-only reconciliation of existing fulfilled orders.

## Isolated verification

Use the Cloud checkout, local Postgres on port 54422, and the repository’s synthetic fixtures. The current Cloud database already contains the activation migration and existing synthetic seed. Do not use a hosted database or a linked CLI command for these steps.

```sh
pnpm exec supabase db start
pnpm exec supabase migration up --local
pnpm exec supabase test db --local supabase/tests/database/commerce_catalog_foundation.test.sql supabase/tests/database/commerce_digital_foundation.test.sql supabase/tests/database/commercial_workspace.test.sql
node --test --test-isolation=none apps/web/app/lib/commerce/providers/*.test.mjs apps/web/app/lib/commerce/server/*.test.mjs
```

To open the actual dashboard in an isolated environment, reuse the project’s local Supabase stack with `pnpm db:start` and local Mailpit. Set `NEXT_PUBLIC_SUPABASE_URL=http://127.0.0.1:54421`, the local `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` and `SUPABASE_SERVICE_ROLE_KEY`, and the test CRM origin as `NEXT_PUBLIC_SITE_URL`. Retrieve the local keys privately from the Supabase CLI. Use the inert test values in the repository’s static checks for SaaS billing, mail and bot protection. Do not copy credentials or customer data from production. Keep Commerce switches off until the environment has the dedicated test account and webhook. Use only synthetic buyers and the dedicated Stripe test cards.

## Merchant dashboard

1. In **Catalog**, publish the intended product names, summaries and images. In **Commerce → Manage store**, activate the storefront and publish eligible variants. Set the variant’s website brand to the exact brand selected below. Published variants with different active brands on the same product are excluded by the scoped feed.
2. In **Commerce → Manage store → US shipping and tax**, choose each supported state or territory, enter flat shipping in USD and an explicit tax rate in basis points, and decide whether shipping is taxable. For example, 825 basis points is 8.25%. Set zero only for an approved zero rate. The system rejects unconfigured destinations. Use state or territory rates only where one rate is appropriate for that whole destination.
3. In **Catalog → Website connections**, create one connection per website and environment. In **Storefront access**, select the exact storefront and brand, save the scope, and copy its one-time feed credential into the website server environment. Enable the website connection when the environment is approved for testing.
4. When the operator completes the Stripe approval below, issue the separate test checkout key in **Storefront access**. Copy it directly to the approved test website’s secret settings. The dashboard distinguishes missing keys, paused scopes, missing provider configuration and configured test access. A configured status confirms settings are present. Verify actual webhook delivery separately.
5. Rotating either key invalidates its predecessor immediately. Revoking the feed key withdraws products and perks. Revoking checkout prevents new requests with that key. Disabling a website connection pauses both. Changing its storefront or brand rotates the feed key and clears Stripe approval. Already-created Stripe sessions still reconcile against their stored provider references.

| Website | Storefront slug | Product brand | Scope restriction |
| --- | --- | --- | --- |
| Third Generation Studios | `tgssc-supply-co` | `TGSSC Supply Co.` | Studio merchandise |
| Molly’s Specialty Sweets | `mollys-specialty-sweets` | `Molly’s Specialty Sweets` | Non-food merchandise. Bakery orders stay on the existing bakery workflow |
| Anjin Iso | `anjin-iso` | `Anjin Iso` | Authorized merchandise and digital products. Public previews use the approved Anjin audio origin. Masters remain private |

## Stripe test account and webhook

In the approved Stripe test account, copy the Stripe account ID and obtain a test secret key. Create an endpoint for each account at `https://<test-crm-origin>/api/commerce/v1/webhooks/stripe?account=<acct_id>`. Subscribe to `checkout.session.completed`, `checkout.session.expired`, `refund.created`, `refund.updated` and `charge.updated`. Save each signing secret in the CRM test environment. Keep this endpoint separate from SaaS billing’s existing Stripe webhook.

| CRM variable | Test environment value |
| --- | --- |
| `COMMERCE_PAYMENT_ENVIRONMENT` | `test` |
| `COMMERCE_STRIPE_ENABLED` / `COMMERCE_CHECKOUT_ENABLED` | `true` after the test account is configured |
| `COMMERCE_STRIPE_WEBHOOK_ENABLED` | `true` after registering the dedicated endpoint |
| `COMMERCE_STRIPE_TEST_ACCOUNTS_JSON` | JSON keyed by Stripe account ID with `secretKey` and `webhookSecret` fields for each account |
| `COMMERCE_STRIPE_TEST_ACCOUNT_ID`, `COMMERCE_STRIPE_TEST_SECRET_KEY`, `COMMERCE_STRIPE_TEST_WEBHOOK_SECRET` | Single-account alternative when the JSON map is unset |
| `COMMERCE_PHYSICAL_CHECKOUT_ENABLED` | `true` after configuring destination rates |
| `COMMERCE_DIGITAL_DELIVERY_ENABLED` | `true` only after the approved private digital asset is ready and mapped to its variant |

Check the account and intended return host before approving the merchant connection in the **test** database. The URLs must be HTTPS, except for isolated localhost testing. Use the same website’s `/storefront-checkout/success` and `/storefront-checkout/cancel` routes. The return page alone is not payment confirmation.

```sql
INSERT INTO private.commerce_website_checkout_approvals(
  connection_id, organization_id, storefront_id, brand, provider_account_ref, success_url, cancel_url
)
SELECT w.connection_id, w.organization_id, w.storefront_id, w.brand,
  '<acct_id>', 'https://<approved-test-website>/storefront-checkout/success',
  'https://<approved-test-website>/storefront-checkout/cancel'
FROM private.commerce_website_scopes w
JOIN public.organizations o ON o.id = w.organization_id
JOIN public.commerce_storefronts s ON s.id = w.storefront_id AND s.organization_id = w.organization_id
WHERE w.connection_id = '<verified-connection-uuid>'::uuid
  AND o.slug = '<verified-merchant-slug>'
  AND s.slug = '<verified-storefront-slug>'
ON CONFLICT (connection_id) DO UPDATE SET
  organization_id = excluded.organization_id, storefront_id = excluded.storefront_id,
  brand = excluded.brand, provider_account_ref = excluded.provider_account_ref,
  success_url = excluded.success_url, cancel_url = excluded.cancel_url
RETURNING connection_id, storefront_id, provider_account_ref;
```

Expect precisely one returned row. A changed or removed approval retires active keys. The merchant can issue a replacement after approval. The migration preserves an existing single unambiguous Stripe configuration and requires reapproval when existing configs disagree. Keep credentials for older Stripe accounts available to reconcile refunds and fees on their existing orders.

## Website server variables

Set `COFFEESHOP_ORIGIN` to the approved test CRM origin, `COFFEESHOP_READ_KEY` to the one-time scoped feed token, and `COFFEESHOP_CHECKOUT_KEY` to the distinct test checkout token. Set `COFFEESHOP_TEST_CHECKOUT_ENABLED=true` only in the authorized test site environment. Keep these variables server-side and out of source control, support conversations and screenshots. The older `COFFEESHOP_COMMERCE_ORIGIN` and `COFFEESHOP_COMMERCE_READ_KEY` remain read aliases, as do Anjin’s `ANJIN_COMMERCE_ORIGIN` and `ANJIN_COMMERCE_READ_KEY`. The site still checks the exact storefront slug and brand. If an older read scope uses a different brand or slug, provision a new scope for the approved storefront.

Anjin’s creative Catalog access uses a separate `ANJIN_CATALOG_READ_KEY` with `ANJIN_COMMERCE_ORIGIN`. `ANJIN_PUBLIC_AUDIO_ORIGIN` permits only approved public previews under `/previews/`. Store masters privately and use Coffeeshop’s approved digital entitlement path for purchased files.

## Printify and reconciliation

1. In **Commerce → Suppliers**, register the numeric Printify shop ID. Map the Printify product ID, numeric variant ID, and estimated USD unit cost to each print-on-demand variant. Verify the currency and approved shop. Paid test orders create fulfillment preparation records and offer a private order details export.
2. For optional read-only reconciliation of an existing fulfilled order, set `COMMERCE_PRINTIFY_READ_ENABLED=true` and `COMMERCE_PRINTIFY_READ_ACCOUNTS_JSON` in the test CRM environment. Use a JSON object keyed by merchant organization UUID. The value for each merchant is an object keyed by numeric USD shop ID with an order-read token as its value. The legacy single shop settings are `COMMERCE_CHECKOUT_ORGANIZATION_ID`, `COMMERCE_PRINTIFY_USD_SHOP_ID` and `COMMERCE_PRINTIFY_READ_TOKEN`. The JSON map takes precedence when present.
3. In a prepared order, choose **Sync cost and tracking** and enter an existing fulfilled Printify order ID. The response must match the preparation ID and exact line item. Cost reconciliation works for an order with multiple shipments. Tracking is imported automatically for one shipment, or recorded manually when necessary. The application does not submit Printify orders.

## Acceptance and approval

- Verify each site’s catalog, brand, eligible variant, availability, quote and tax, checkout cancellation and return, and My Perks link. Check only one Stripe session for a repeated request. Use Stripe’s test event history to confirm signed event delivery.
- In **Commerce**, verify payment and physical preparation or authorized digital delivery. In **Rewards**, set an approved test points budget and redeem a free or points offer after giving purchase-matching consent. Apply test partial and full refunds to verify points reversal, order history, entitlement revocation and cancellation of unshipped fulfillment.
- In **Financials**, filter for test records and reconcile payments, fees, refunds and any existing supplier cost. Confirm the amounts are excluded from actual operating results.
- Review Coffeeshop #19 before its dependent website drafts, TGS #41, Molly’s #33 and Anjin Iso #1. TGS #38 and MSS #32 offered separate read-only merchandise implementations. Their discovery entry points now lead to the unified storefront. The TGS #40 guides and tests were incorporated into #41. Coffeeshop #15 is independent authentication work. Both branches carry its Vercel deployment exclusion. No draft was merged or closed by this run.
- Live activation needs separate executive and technical approval for a live payment implementation, account ownership and charge responsibility, signed live webhooks, shipping and tax policies, customer and refund policies, rewards funding, digital rights, supplier execution and operating reconciliation. Confirm authorized targets and release order before any production migration, deployment or credential installation. Current switches reject live mode. Add and review a separately authorized fulfillment submission flow before placing supplier orders through Coffeeshop.
