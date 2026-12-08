# Managed CRM Partner access

Managed CRM Partner access allows Third Generation Studios (TGS) to cover a workspace’s CoffeeShopCRM access through a separate service agreement. The agreement, price, invoicing, and payment remain with TGS. Every workspace still has its normal CRM billing row. Platform operators grant CRM access to a workspace for a specific period. Existing workspace roles, legal acceptance, and tenant policies continue to govern who can use its data and features.

## Architecture

| Area | Source of truth |
| --- | --- |
| Paid billing | `billing_plans`, `organization_subscriptions`, Stripe checkout reservations and plan-change state retain the Free, Starter, and Pro IDs. Signed webhook sync, checkout verification, recovery, portal access, and billing diagnostics continue to use those IDs. Partner has no Stripe price or purchasable plan ID. |
| Managed access | `private.crm_partner_entitlements` holds the grant period and an opaque agreement reference. A single database resolver determines whether the grant is current. Legacy `organization_benefits` continue to track separate capacity bonuses. |
| Capacity | `private.get_effective_subscription_limit` resolves member, contact, estimate, and job limits. The same limits serve insert and activation triggers, contact import, and the subscription usage RPC. Catalog capacity resolves through `private.get_catalog_capacity_limit`. Lead capture, conversion, invitations, and member activation continue through their existing database checks. |
| Workspace access | Role checks and RLS apply to the same organization-scoped rows. Workspace creation still creates a Free billing row and an active initial owner. A managed grant changes neither membership nor legal acceptance. |
| Presentation | Settings shows the access label alongside effective resource usage. Billing continues to read the separate Stripe relationship. Platform organization management labels the pre-existing benefit controls as legacy. |

## Access and billing precedence

- An unrevoked grant applies from `starts_at` inclusive to `ends_at` exclusive, using the database clock. A future, expired, or revoked grant contributes no access. Activation and expiry are evaluated on demand without a scheduled job.
- When a grant is current and CRM billing is active or trialing, each resource uses the higher applicable allowance. A paid plan’s existing unlimited allowance still applies where applicable. Existing legacy Partner and Partner+ bonuses keep their current rules.
- When a grant is current and CRM billing is suspended, the finite managed allowance applies. The grant does not alter raw Stripe status. Without a current grant, existing subscription status and capacity rules apply, including the pre-existing suspension behavior.
- The Stripe webhook continues to verify the signature and retrieve current Stripe state before applying eligible updates. Customer, subscription, reservation, and plan-change checks continue to apply. Duplicate or older notifications cannot write managed grants. Cancellation or payment failure may change the Stripe billing and plan entitlement according to the existing synchronization rules. The managed grant still applies through its approved end date. An unresolved verified plan change can retain the previous CRM plan under the existing rules.
- A valid paid Stripe subscription continues independently. Settings show **Partner** and **Managed by Third Generation Studios** while the grant is current. The billing page presents any separate Stripe relationship and keeps the relevant billing management available. New in-app Checkout is blocked during managed access. The grant path requires reconciliation of a pending Checkout reservation before a new grant is recorded. A scheduled grant can coexist with paid checkout legitimately begun before its start. Stripe may still invoice a separate subscription until its owner resolves it through normal billing management.
- Expiry and revocation remove the managed allowance. The workspace falls back to its remaining plan and any applicable legacy benefits. Existing records, workspace roles, catalog data, website connections, and paid billing survive. Current usage may exceed the new capacity. Creating more resources or activating additional members is blocked by the usual limits, without deleting or demoting existing records or members.

## Proposed resource limits

Managed access retains the existing CRM feature and role rules. It proposes the Pro seat and catalog allowances and finite caps where Pro billing is unlimited. The founder should review every cap before provisioning. Limits from an independently valid subscription or legacy benefit may be higher.

| Resource | Managed allowance |
| --- | ---: |
| Active members | 10 |
| Customers | 5,000 |
| Leads | 3,000 |
| Estimates | 250 |
| Jobs | 250 |
| Catalog templates | 100 |
| Catalog versions per template | 100 |
| Catalog items | 1,000 |
| Catalog image slots | 1,000 |
| Catalog sections per item | 30 |

The existing platform administrator exemption for lead and customer capacity still applies to the operator’s own authorized actions. It does not grant workspace membership or alter what ordinary users can create.

## Operator provisioning

Use an approved operator client with the individual operator’s authenticated Supabase session. The grant and revoke RPCs require an existing TGS platform owner or admin and record that account as the audit actor. Organization ownership and workspace administration confer no grant authority. Use the project’s normal authenticated RPC client and retain its user session. Never substitute a shared service-role credential or put an access token in logs, shell history, an issue, or a ticket.

1. Confirm the intended CRM workspace UUID against the operator organization directory. Verify the signed TGS agreement, approved dates in UTC, and the approved capacity policy. Resolve any pending Stripe Checkout through the existing billing support process. Record any separate paid Stripe subscription for the owner to review.
2. Generate a unique UUID for the grant and record it alongside an opaque internal agreement reference. Submit the approved values to the grant RPC. The values below are synthetic examples.

   ```ts
   const { error } = await operatorClient.rpc("grant_crm_partner_access", {
     org_uuid: "00000000-0000-4000-8000-000000000101",
     grant_uuid: "00000000-0000-4000-8000-000000000201",
     starts_at: "2027-01-01T00:00:00Z",
     ends_at: "2028-01-01T00:00:00Z",
     agreement_ref: "agreement-001",
   })
   if (error) throw new Error(`Managed access grant failed (${error.code})`)
   ```

3. If confirmation is lost, retry with the exact same request UUID and parameters. Review the `crm_partner_granted` audit row in `platform_admin_audit_logs`, scoped to the workspace UUID. Check the recorded grant ID and period. From a member session, verify Partner in settings and the expected effective usage limits. An operator session without workspace membership cannot use the member-facing status RPC.
4. To revoke early, call `revoke_crm_partner_access` with the same `org_uuid` and `grant_uuid`. Confirm the `crm_partner_revoked` audit row and the remaining workspace plan. A repeat of the same revoke is safe. For a new term, use a fresh grant UUID and a non-overlapping period. To correct an existing term, revoke it first, then grant the corrected term with a fresh UUID. A change to billing or membership requires its usual separate authorization.

The member-facing status RPC returns only a current-access boolean to active members of that workspace. Agreement references, periods, and grant history are kept in the private grant table and the platform-only audit log. Keep prices, contract text, contact information, and credentials out of the reference field. The operator retains the agreement and any negotiated rate in the approved commercial system.

## Eckert Golf onboarding after approval

1. Confirm the approved agreement and term, team roles, and capacity with Adrian. Keep the grandfathered commercial terms on the TGS agreement and billing record. Check the CRM organization directory for an existing workspace. Reuse it if it is the confirmed client workspace.
2. If a workspace is needed, use the existing platform **Prepare a client workspace** flow with the verified business details and approved business timezone. That step creates the workspace without sending invitations. Record the workspace UUID and grant the approved managed period using the operator procedure above before onboarding the team.
3. The existing owner invites David as Admin in **Settings → Team members**. David signs in, accepts the current legal terms and invitation, and verifies active membership. The existing owner then promotes David to Owner through the same team settings. Verify David has active owner access before changing the setup owner’s membership.
4. David invites Frank as Admin or Member according to his responsibilities. If Adrian is the temporary setup owner, David changes Adrian’s role to Admin for authorized technical support. Otherwise, David invites Adrian as Admin and removes the temporary setup owner once the approved access is confirmed. Confirm the final roster through the existing team settings.
5. With the approved users, verify the Partner label, expected limits, and billing status. Confirm that existing customers, catalog access, and website inquiry connections are associated with the correct workspace before any real-world onboarding or intake validation. Use each existing feature’s normal controls for setup and verification.

## Deployment and rollback

Apply the two migrations in order before rolling out the app version that reads the Partner RPC. The schema change creates no grants and does not rewrite existing billing, benefits, or customer data. Review the finite baseline and operator roster, agree on the provisioning and first-customer release plan, and verify synthetic grant, downgrade, and rollback paths before authorizing production provisioning.

For one workspace, revoke its managed grant and confirm the remaining access and billing. For a code rollback, roll back the app first. The additive schema can stay in place for audit retention. A database rollback requires a forward-reviewed migration restoring the previous capacity functions and removing or disabling managed access and the new checkout guard after facilitated customer review. Preserve grant and audit history. Do not drop the entitlement table or revert unrelated Stripe or membership changes as an incident response.

## Local verification

Run `pnpm exec supabase test db --local` against a disposable Supabase instance with the repository’s synthetic seed enabled. The Partner suites cover lifecycle and authorization, capacity, and Stripe synchronization at the database boundary. Run `node --test --test-isolation=none apps/web/tests/crm-partner-billing.test.mjs` from the repository root for mocked subscription rendering and Checkout guard checks.
