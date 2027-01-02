# Coffeeshop Commercial V1 production release

**Decision pending.** Adrian authorizes the production window and approved refs. Alfred reviews evidence and compatibility. Tony coordinates engineering. Incremental expenditure is $0. Commerce remains in a browse-only configuration where an approved read feed is available.

## Review inputs

- [Commercial draft #19](https://github.com/AdrianHenry15/coffee-shop-crm/pull/19) at `00006e2b9e3f7953d1c6fabfdb51d81a5f12bf00` and [authentication #15](https://github.com/AdrianHenry15/coffee-shop-crm/pull/15) at `a3cda6bab66d5488939b48217c3fbd3c29ffd9f5`. Combine #19 with the hydration/POST safeguards, shared password controls and browser regression script from #15. #19 already included the #15 Vercel exclusion. Keep all prior exclusions and exclude the combined draft branch. The existing activity cron remains scheduled.
- The original GitHub quality workflows passed for [#19](https://github.com/AdrianHenry15/coffee-shop-crm/actions/runs/53303777309) and [#15](https://github.com/AdrianHenry15/coffee-shop-crm/actions/runs/50174453474). Reuse those runs and the targeted database, auth browser and provider evidence recorded on the drafts. Obtain the combined draft's CI result for the new database guard and the actual reviewed tree.
- COFFEE-LOCAL-002 is the founder-reported successful Stripe sandbox lifecycle. It covered the hosted test payment, associated reward allocation, refund and financial reconciliation. The sanitized transaction evidence was unavailable here. Attach a redacted evidence record with test run date, reviewed revision, order and event references, charged subtotal/tax/shipping/total, points credited/allocated/reversed, refund and fees in cents and resulting test net. Verify the refund and fees against Stripe test history and verify the record is excluded from actual operating totals. No fixture data or account credentials belong in the release.

## Production configuration after approval

| Surface | Approved state |
| --- | --- |
| CRM Vercel and DNS | Serve `coffeeshop.thirdgenerationstudios.com` on the existing `coffee-shop-crm` production project with verified TLS. Use the exact DNS target shown for that project. Keep `coffeeshopcrm.thirdgenerationstudios.com` serving that deployment as an alias without a blanket redirect. Keep the existing Supabase project and CRM Vercel project/root. |
| CRM web environment | Set `NEXT_PUBLIC_SITE_URL=https://coffeeshop.thirdgenerationstudios.com` on the approved release deployment. Existing browser sessions are host scoped. Both hosts accept confirmation/recovery and hosted lead form requests on their own origin. Keep known integration endpoints and credentials available on the legacy host. |
| Supabase Auth | Set Site URL to `https://coffeeshop.thirdgenerationstudios.com`. Ensure `https://coffeeshop.thirdgenerationstudios.com/auth/confirm` and `https://coffeeshopcrm.thirdgenerationstudios.com/auth/confirm` are allowlisted and retain existing required callback paths. Install the reviewed confirmation and recovery copy from `supabase/templates`, with token-hash callbacks. Review existing invite and email-change template copy in the dashboard, preserving both email-change legs and their token semantics. Verify hosted template paths and SMTP identity before cutover. |
| CAPTCHA and email | Ensure the existing Turnstile site permits both hosts and keep its keys. Verify confirmation, recovery, email change and workspace-invite link generation on approved test inboxes. Keep existing SMTP/Resend credentials and verified sender domain, using the Coffeeshop display name if editable independently. |
| CRM commerce | Set `COMMERCE_PAYMENT_ENVIRONMENT=test`. Set `COMMERCE_CHECKOUT_ENABLED`, `COMMERCE_STRIPE_ENABLED`, `COMMERCE_STRIPE_WEBHOOK_ENABLED`, `COMMERCE_PHYSICAL_CHECKOUT_ENABLED`, `COMMERCE_DIGITAL_DELIVERY_ENABLED`, `COMMERCE_PRINTIFY_READ_ENABLED` and `COMMERCE_TEST_PURCHASE_REWARDS_ENABLED` to `false`. Leave `private.commerce_test_reward_merchants` empty. Keep test Stripe and Printify credentials and checkout scope approvals out of production. Supplier submission has no production path in this candidate. |
| Existing billing | Retain the current `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, live plan/price mappings, existing `/api/stripe/webhook` destination and the Eckert Golf/Website Manager provider configuration. Existing subscription handlers, portal and billing identifiers carry forward. Review provider-managed display labels for a later separately approved Stripe change. |
| TGS, MSS, Anjin | Set `COFFEESHOP_TEST_CHECKOUT_ENABLED=false` on all three production sites. Leave `COFFEESHOP_CHECKOUT_KEY` and the test account credentials unset. After CRM acceptance, approved read-only storefronts may use server-side `COFFEESHOP_ORIGIN=https://coffeeshop.thirdgenerationstudios.com` and their own scoped `COFFEESHOP_READ_KEY`. Retain legacy env aliases, TGS lead credentials and Anjin's independent Catalog/audio settings. Without an approved published feed, keep the section unconfigured. |

## Exact migration inventory

The repository baseline at `38efa34366ffa7268f30e01619854f44307ee76d` contains 177 migration files. Production ledger equality with that baseline is a release condition. The combined candidate adds 18 migrations, in this order, for 195 total. Never include local seeds, importer assets, fixture credentials, supplier orders or local ledger repairs.

- `20270101130000_commercial_workspace.sql`
- `20270101140000_rewards.sql`
- `20270101150000_financials.sql`
- `20270101160000_commercial_integrations.sql`
- `20270101170000_test_fulfillment.sql`
- `20270102100000_commerce_checkout_expirations.sql`
- `20270102101000_rewards_discovery.sql`
- `20270102101500_verified_commerce_purchases.sql`
- `20270102102000_financial_recurring_expenses.sql`
- `20270102110000_physical_checkout.sql`
- `20270102110500_commerce_settlement.sql`
- `20270102111000_physical_fulfillment.sql`
- `20270102113000_commerce_reward_reversals.sql`
- `20270102114000_commerce_supplier_costs.sql`
- `20270102115000_commerce_financial_lifecycle.sql`
- `20270102120000_scoped_website_checkout.sql`
- `20270102121000_merchant_storefront_connections.sql`
- `20270102122000_gate_test_purchase_rewards.sql`

The early migrations add workspace, rewards, financial and fulfillment capabilities. The next group builds on the existing Catalog, payment and order ledgers. The final migrations introduce scoped merchant connections and close the direct authenticated test-reward path by default. The website manager financial view reads existing invoice/workspace relationships and excludes already-linked Stripe invoices. Validate both existing records and zero-data workspaces. Preserve actual billing and settlement history during rollout.

## Deployment order and stop conditions

1. **Pin release inputs.** Record the combined draft head and tree, current main, current production deployment IDs for all four projects, approved Supabase reference, and DNS, Auth and environment snapshots. Confirm the allowed build quota, rediscover any updated draft heads and require CI and Alfred's compatibility verdict. Review the candidate against unchanged billing webhook, plan, customer and Website Manager API contracts. Check existing tenant membership, subscriptions, Eckert entitlement and Website Manager invoice deduplication from authorized read-only views. Avoid copying live records or replaying live webhook events.
2. **Stage host compatibility and production controls.** After approval, verify the canonical DNS/TLS alias and both provider allowlists. Keep the legacy host and current integrations available. Stage the CRM env and hosted mail cutover for the accepted app. Keep all checkout, rewards, delivery and supplier controls disabled. Verify the Vercel main deploy trigger so the approved merge causes only one deployment.
3. **Compare the database ledger.** On the authorized founder workstation, use a separate clean checkout of the pinned CRM head and the repository-pinned Supabase CLI. Confirm the project in the dashboard. Run the link, list and dry-run commands below. Hold on any remote-only version, unexpected missing version, mismatch or seed selection.
4. **Take one encrypted milestone backup.** Immediately before apply in the quiet window, use the external encrypted drive if mounted and verified. The approved alternate must also be verified encrypted and outside Git and sync. Use the [ENG-002 capture and recovery procedure](https://github.com/AdrianHenry15/tgs-engineering/blob/main/runbooks/database-backup-recovery.md). From the engineering checkout on the authorized encrypted desktop, run:

   ```bash
   manage-bde -status
   backup_dir="/e/TGS-Recovery/coffee-shop-crm-COFFEE-RELEASE-004-$(date -u +%Y%m%d-%H%M%SZ)"
   py -3 scripts/recovery/database_recovery.py capture "$(cygpath -w "$backup_dir")" --project-ref "$coffee_release_project"
   # Review and include the approved managed overlay and checks before sealing.
   py -3 scripts/recovery/database_recovery.py seal "$(cygpath -w "$backup_dir")"
   py -3 scripts/recovery/database_recovery.py verify "$(cygpath -w "$backup_dir")"
   py -3 scripts/recovery/database_recovery.py restore "$(cygpath -w "$backup_dir")" --checks "$(cygpath -w "$backup_dir/recovery-checks.sql")"
   ```

   Record the sanitized manifest verdict, recovery point, isolated restore result and separate Storage bytes verification. No encrypted external drive or approved production backup credentials were available in this workspace. This checkpoint is pending. Hold migration if encrypted capture and recovery cannot be verified.

5. **Apply and confirm schema before merging.** Run the commands in these two gated blocks. Confirm every new version and the empty rewards allowlist and checkout approvals before the production merge. Stop on error. Keep the original application serving while checking the forward schema.

   ```bash
   git switch --detach "$approved_coffee_release_sha"
   git rev-parse HEAD 'HEAD^{tree}'
   read -r -p 'Approved production Supabase project ref: ' coffee_release_project
   pnpm exec supabase link --project-ref "$coffee_release_project"
   pnpm exec supabase migration list --linked
   pnpm exec supabase db push --linked --dry-run
   # Stop here until the exact ledger and the one milestone backup are verified.
   ```

   ```bash
   pnpm exec supabase db push --linked
   pnpm exec supabase migration list --linked
   pnpm exec supabase db push --linked --dry-run
   unset coffee_release_project
   ```

6. **Release and accept CRM.** With explicit merge and deploy approval, verify the approved head and current main immediately before merge. Require the reviewed tree in the resulting production build. Accept canonical and legacy auth, tenant access and customer navigation, Eckert Golf plan/entitlement and Website Manager invoice display using approved accounts. Verify the old subscription endpoint's provider delivery history from existing events. Verify checkout and purchase rewards fail closed and payment-related UI accurately shows availability. Use a synthetic account for any authorized mail smoke checks.
7. **Release sites in dependency order.** After CRM acceptance, release TGS ([draft #41](https://github.com/AdrianHenry15/third-generation-studios/pull/41)), then MSS ([draft #33](https://github.com/AdrianHenry15/mollyspecialtysweets/pull/33)), then Anjin Iso ([draft #1](https://github.com/AdrianHenry15/anjin-iso/pull/1)). TGS #38/#40 and MSS #32 are incorporated in their coordinated drafts. Verify each site's deployment and scoped public feed before proceeding. Confirm TGS product/help links and Studio Sessions, MSS bakery navigation and separate merchandise, and Anjin approved public previews and private masters. Confirm each shop hides checkout and returns an unavailable response at its checkout endpoint. Approve published products and read scopes independently.

## Rollback

- Before apply, hold if the ledger, exact candidate, encrypted backup, draft CI or production configuration differs. After an interrupted apply, stop all merges and compare ledger and schema to the reviewed inventory. Earlier migrations can have committed. Review the exact impact and use a corrective migration or verified recovery plan. No automatic replay, migration repair or destructive down migration.
- After deployment, pause remaining sites. Remove affected site feed credentials or disable the scope to hide storefront data. Roll back affected sites in reverse order to the captured Vercel deployment IDs, then roll back the CRM project using Vercel Instant Rollback to the captured production deployment ID. Restore Site URL and hosted email templates with the old app configuration if needed. Keep the legacy host and preserve existing provider routing. Record the deployed revision and freeze further main deploys pending Git alignment.
- Keep additive schema, customer data, billing, rewards and settlements. Prefer a reviewed forward correction for data/schema impact. If restore is required, obtain a separate recovery decision, verify an isolated restore, and reconcile intervening writes, Stripe events and storage before authorizing any cutover.
