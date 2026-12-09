# CoffeeShopCRM v1 developer guide

See [Managed CRM Partner access](managed-crm-partner-access.md) for operator provisioning, subscription precedence, and capacity limits.

## Public contact forms

Owners and admins enable a form under Settings → Lead capture. Share the
generated `/contact/<formId>` link with visitors. Website inquiries appear
in Leads with the Website form badge.

The hosted form submits JSON to `POST /api/public/lead-forms/<formId>`.

| Field          | Description                                               |
| -------------- | --------------------------------------------------------- |
| `submissionId` | UUID. Reuse it when retrying the same message.            |
| `name`         | Visitor name, up to 200 characters.                       |
| `email`        | Visitor email, up to 254 characters.                      |
| `phone`        | Optional phone number. Send an empty string when omitted. |
| `message`      | Inquiry, up to 5,000 characters.                          |
| `captchaToken` | Fresh Turnstile token for the `lead_capture` action.      |
| `website`      | Optional spam trap. Leave empty or omit it.               |

The endpoint checks the request origin against `NEXT_PUBLIC_SITE_URL`.
For v1 website integrations, link to the hosted form. The submission
endpoint is part of that form's implementation.

Successful submissions create a lead with `source = 'website_form'`.
Repeated submissions with the same ID and content create one lead.
The endpoint applies visitor limits, form limits, and the workspace's
subscription capacity. A response contains `success` and `message`.

## Customer estimate review

Owners and admins send a review link from the estimate details page.
Issuing a link moves a draft to Sent and locks the line items. The send
control reports link creation and email submission separately.

The review link expires after seven days. Sending a new link replaces the
old one. Staff can also revoke it. Anyone holding the active link can
review and respond, so share it privately.

An accepted estimate can open the job form with the customer and estimate
selected. Once a job is linked, the estimate page shows View job.

## Beta configuration

Set `NEXT_PUBLIC_SITE_URL` to the beta origin. Configure the matching
`NEXT_PUBLIC_TURNSTILE_SITE_KEY` and `TURNSTILE_SECRET_KEY` and allow the
beta hostname on the widget. Set `LEAD_RATE_LIMIT_SECRET`, the Supabase
server credentials, and `RESEND_API_KEY` and `RESEND_FROM_EMAIL` in the
beta environment. Keep server credentials out of Git.

## Deferred beta checks

- [ ] Submit a signed-out contact inquiry and verify the badge and message
      in the correct workspace. Disable the form and confirm the link closes.
- [ ] Send an estimate to a test inbox and compare the customer and CRM totals.
- [ ] Accept one estimate and decline another. Check the CRM response and time.
- [ ] Replace or revoke a review link and confirm the old link cannot respond.
- [ ] Schedule a job from an accepted estimate. Reopen the estimate and confirm
      View job points to that job.

## Deferred billing checks

Use Stripe test mode with a dedicated test workspace.

- [ ] Cancel Checkout, then choose the same plan and confirm it resumes.
- [ ] Switch plans during an open Checkout and confirm the old session expires.
- [ ] Complete payment and confirm the correct plan and limits activate.
- [ ] Recover a paid Checkout before its webhook syncs.
- [ ] Recover a missing session association for open, paid, and expired sessions.
- [ ] Confirm an unmatched checkout attempt stays blocked for support review.
- [ ] Confirm repeated recovery and webhook delivery do not duplicate activation.
- [ ] Confirm admins, members, suspended users, and outsiders cannot manage billing.
- [ ] Fail a renewal payment, then pay its invoice and confirm the subscription status and appropriate plan access recover.
