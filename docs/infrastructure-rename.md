# Coffeeshop infrastructure rename checklist

- [ ] Obtain separate approval for each external change. Inventory domains, DNS, TLS, Vercel aliases, repository references, package names, CI and partner integrations.
- [ ] Map Supabase project identifiers, callback URLs, email links, allowed origins, storage URLs and Stripe webhook endpoints. Keep existing identifiers and idempotency keys stable.
- [ ] Test both hostnames in isolation. Verify login, invitations, checkout callbacks, website feeds, cookies and redirects before switching traffic.
- [ ] Coordinate partner updates and monitor failed logins, webhook delivery and API errors. Restore the previous routing and callback configuration if checks fail.
- [ ] Retire aliases only after confirming dependent clients have migrated.
