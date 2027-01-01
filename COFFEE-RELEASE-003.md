# COFFEE-RELEASE-003

## Release boundary

The candidate starts at COMM-001 merge c97514d. Apply the 15 new SQL files in
filename order from 20261230170000 through 20270101120000. The last migration
adds an empty, private website scope table. The release contains no inventory
publication or credential provisioning. Keep local seeds, importer output,
test orders, storage fixtures, and local environment files out of deployment.
The six ledger repairs were specific to the isolated local database.

## Product reads

GET /api/commerce/v1/products returns up to 20 products per page. Use
?page=2 and pagination.hasMore for subsequent pages. GET
/api/commerce/v1/products/[slug] returns a single product. Both use a dedicated
Bearer commerce_read_ key with 64 lowercase hexadecimal characters generated
from 32 random bytes. Store only the SHA-256 digest of the entire key in
private.commerce_website_scopes. The server resolves the enabled Catalog
connection, matching organization, active storefront, and exact variant brand.
Each connection has one scope. Use separate connections and read keys for
Third Generation Studios and Molly's Specialty Sweets. Catalog credentials
continue to use the original Catalog endpoints.

The response includes storefront name, slug, brand and currency, plus public
product name, slug, Catalog summary, primary image and available variant names
and retail prices in cents. Published Catalog items require active Commerce
products and active, available variants. Catalog images exclude working drafts
and use ten-minute signed URLs. The fallback is an HTTPS Printify mockup.
Missing or disabled credentials return 401, hidden products return 404 and
exhausted connection capacity returns 429. Responses use private, no-store.

Configure COFFEESHOP_COMMERCE_ORIGIN and COFFEESHOP_COMMERCE_READ_KEY only on
the corresponding website server. Both sections hide on missing configuration,
wrong brand, empty results or feed failure. The sites show the first 20 products.
Review and approve each design, image, price and Catalog summary before
publication. The eight local print-on-demand products are drafts and have no
Catalog summaries. Supplier availability alone does not authorize publication.

## Release checks and rollback

The isolated replay applied 177 migrations and the synthetic seed. The database
suite passed 1,258 checks, and Commerce and partner billing passed 180 Node
checks. The authenticated browser session covered desktop and mobile navigation,
Catalog, Commerce, grid, carousel, white square images and draft price updates.
The local API verified published and hidden products, dedicated credentials and
Catalog compatibility. A simulated Stripe payment used the SDK signature
verifier, mocked provider responses and the real local checkout, confirmation
and delivery RPCs. Unpaid and cross-tenant downloads failed, and duplicate
confirmation returned the existing result. A Stripe-hosted test session and
production verification remain outstanding.

Disable a website connection to revoke its feed. Remove the website read key
to hide the section. Revert website changes before reverting the CRM application.
Retain the additive schema and payment records when rolling back application code.

Keep COMMERCE_CHECKOUT_ENABLED, COMMERCE_STRIPE_ENABLED,
COMMERCE_STRIPE_WEBHOOK_ENABLED and COMMERCE_DIGITAL_DELIVERY_ENABLED off.
Live activation requires separate approval, merchant onboarding and a verified
provider-backed checkout, shipping and tax calculation, buyer authorization,
fulfillment and supplier order controls, refunds, disputes, reconciliation,
retries and operational monitoring. Physical orders are currently rejected.
