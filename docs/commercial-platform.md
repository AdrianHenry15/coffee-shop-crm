# Coffeeshop commercial preview

## Local startup

Use Node 24 and pnpm 12.3.4. From the repository root run `pnpm install --frozen-lockfile`. Reuse the local Supabase project on API port 54421 and database port 54422. If it is stopped, run `pnpm db:start`. Run `pnpm exec supabase migration up --local`. A fresh start loads the synthetic seed. Avoid resetting an existing database.

Configure the web process with the local URL `http://127.0.0.1:54421`, the local publishable and service role keys from `pnpm exec supabase status`, and `NEXT_PUBLIC_SITE_URL=http://localhost:3000`. Use the variable names in the static checks workflow. Keep keys local and use inert Stripe and email values. Leave Commerce payment and delivery switches disabled. Run `pnpm --filter web dev` and open http://localhost:3000. Use a test account and local Mailpit on port 54424 for email confirmation.

## Commerce

An owner or administrator can create a storefront, activate it and add a published Catalog product. Add draft variants with the exact brand used by the website connection. Enter prices in USD cents. Map a supplier before publishing print-on-demand variants. Digital variants require a ready asset. Activate a storefront and explicitly publish the product to make eligible variants available to its scoped feed.

The physical checkout preview simulates a shipment using the variant price and quantity. Shipping and tax are outside the preview. Actual orders show their payment and fulfillment history. Linking a CRM customer is optional.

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

This milestone still requires dedicated test Stripe credentials and redirects, a signed test webhook endpoint, approved storefront and website scopes, and ready digital assets for end-to-end partner testing. Physical checkout, tax and shipping quotes, supplier submission and payment refund and fee synchronization require additional implementation. Leave live checkout inactive.

To roll back the application, revert the sprint commit and disable the Stripe expiry event subscription if needed. Preserve provider events, cancelled order history and financial records.
