# Website Manager billing database checks

This runner keeps the ten billing behavior groups from the ECK-BILL-003 evidence and adds four optional legacy compatibility groups. It uses the checked-in synthetic fixture and migration contents at CRM revision `b3d9e44b67a01f60d2073dc9eeb28fc235c3d3ec`. The protected test cluster is newly created for each run. No connection URL or Stripe credentials are accepted.

Run from the candidate CRM checkout with Node 24, PostgreSQL 17 tools, Git and an existing local installation of `pg` 8.16.3. Use a non-root account with private socket support and writable `/tmp`. The optional compatibility tests require a local Website Manager checkout with dependencies installed and Git objects for `cd92274` and `f47d6d1`. The harness loads those webhook handlers directly from Git and uses the installed Stripe SDK for signing. All Stripe resource calls are synthetic.

```bash
node supabase/tests/website-manager/validate-billing-db.mjs \
  . /path/to/postgresql17/bin /path/to/node_modules/pg \
  supabase/migrations/20261213120000_wm_checkout_authorization_lifecycle.sql \
  supabase/migrations/20261213120100_wm_checkout_legacy_bind_compat.sql \
  /path/to/tgs-website-manager
```

Expect `RESULT 14/14 groups passed.` The legacy handler's retryable failures and the new handler's reconciliation report are expected log messages. Omit the last two arguments together to run just the original ten groups. The script stops and removes its cluster from `finally`. Some checks commit synthetic transactions so separate connections can observe them.
