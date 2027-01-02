type Access = "manager" | "owner"

export type WalkthroughStep = {
  id: string
  page: string
  target: string
  title: string
  description: string
  access?: Access
  fallback?: string
}

type Module = {
  id: string
  title: string
  access?: Access
  steps: WalkthroughStep[]
}

function step(
  id: string, page: string, target: string, title: string, description: string,
  access?: Access, fallback?: string,
): WalkthroughStep {
  return { id, page, target, title, description, access, fallback }
}

export const workspaceModules: Module[] = [
  { id: "crm", title: "CRM and customer management", steps: [
    step("lead", "leads", "lead-form", "Capture an inquiry", "Enter a name and any contact details or notes. Use Leads to follow up and convert a qualified lead into a linked customer."),
    step("customer", "customers", "customer-form", "Add a customer", "You can add a customer directly. Open their record to see details and activity. Commerce orders can optionally link to an existing workspace customer."),
  ] },
  { id: "work", title: "Estimates, jobs and scheduling", steps: [
    step("estimates", "estimates", "estimate-list", "Track estimates", "Open an estimate to review its status and line items. A customer can accept or decline a sent review link without signing in."),
    step("draft", "estimates", "estimate-services", "Prepare a draft estimate", "Choose an existing customer, add quantities and unit prices, and review the total. Sending locks the line items.", "manager", "estimate-create"),
    step("create-job", "jobs", "job-create", "Create a job", "Choose a customer and optionally link an accepted estimate. Schedule job on an accepted estimate preselects both records.", "manager"),
    step("jobs", "jobs", "job-list", "Track work", "Open a job to review its progress. Owners and admins manage details and assignments."),
    step("schedule", "schedule", "schedule-overview", "Check upcoming work", "Scheduled jobs appear with their customer and employees. Times use the workspace timezone."),
  ] },
  { id: "catalog", title: "Catalog and product management", steps: [
    step("templates", "catalog", "catalog-templates", "Choose a template", "Templates define the fields for products and services. Published catalog products can be added to Commerce storefronts as drafts."),
    step("create", "catalog", "catalog-create", "Create a catalog product", "Choose New item, select a product template, and prepare its details and images. Publish it in Catalog before adding it to a storefront.", "manager"),
  ] },
  { id: "commerce", title: "Commerce and storefronts", access: "manager", steps: [
    step("catalog", "catalog", "catalog-create", "Prepare a product in Catalog", "Create a product with a suitable template and publish the Catalog item so you can add it to Commerce."),
    step("store", "commerce", "commerce-store", "Configure a storefront", "Choose a name and a unique slug. In Manage store, activate the storefront when ready and add a published Catalog product as a draft."),
    step("variants", "commerce", "commerce-merchandise", "Set up variants and pricing", "Open a draft merchandise card to add variants with a SKU, website brand, fulfillment type and retail price. Estimated margins exclude shipping, tax, fees and other expenses."),
    step("suppliers", "commerce", "commerce-supplier", "Map a supplier", "Add a Printify shop and map the product ID and numeric variant ID. Paid test purchases use the mapping recorded at checkout to prepare order details for review."),
    step("publish", "commerce", "commerce-merchandise", "Publish eligible merchandise", "Open the draft card and review its variants before choosing Publish product. The storefront must be active. Digital variants need a ready asset and print-on-demand variants need a supplier mapping."),
    step("website", "commerce", "commerce-websites", "Connect your website", "Open Website connections, choose a storefront and its exact product brand, and issue a dedicated feed key. An operator approves the Stripe test account before you can issue the separate checkout key."),
    step("orders", "commerce", "commerce-orders", "Review orders and fulfillment", "Open an order to check status, items and fulfillment details. You can optionally associate a CRM customer. Digital and physical checkout use Stripe test mode. Configure destination shipping and tax under Manage store. Paid physical orders can record shipments. Verified refunds update purchase history and reverse eligible points. Processor fees and supplier costs stay separate from actual operating results in Financials."),
  ] },
  { id: "rewards", title: "Rewards & Perks", access: "manager", steps: [
    step("program", "rewards", "rewards-program", "Set up merchant-funded rewards", "Choose how many points members earn per dollar and set a lifetime budget. The budget cannot fall below points already issued. A zero budget still allows free perks, and points have no cash value."),
    step("offers", "rewards", "rewards-offer", "Create an offer", "After setting up a program, choose New offer. Set a cost of zero for a free perk, or charge points. Set the offer dates, redemption limit and any confirmed-purchase requirement.", undefined, "rewards-program"),
    step("eligibility", "rewards", "rewards-program", "Understand referrals and claims", "Share your merchant slug or opt into discovery in My Perks. Members who consent can claim points on eligible confirmed test purchases matched to their verified email. A qualifying first claim can earn the referrer a bonus. Refunds reduce purchase points and referral credits proportionally. Members redeem eligible offers in My Perks."),
  ] },
  { id: "financials", title: "Financials", access: "manager", steps: [
    step("record", "financials", "financial-record", "Record income or expenses", "Use Add transaction to enter the amount, date, type, status, category and a unique reference. Projected income and expenses can repeat monthly for up to five years."),
    step("status", "financials", "financial-results", "Read actual, pending and projected income", "Actual income has been received. Pending income is expected but unpaid, and projected income is a forecast. Estimated net profit subtracts refunds, supplier costs, fees and expenses from actual revenue. Transfers and test payments are excluded."),
    step("sources", "financials", "financial-results", "Check reporting sources", "Verified Commerce payments, refunds, processing fees and supplier costs appear as test records. For linked Website Manager Stripe invoices, live paid invoices count as actual income, live open invoices count as pending, and test invoices are excluded from totals. Enter other verified transactions as needed."),
    step("period", "financials", "financial-period", "Filter the reporting period", "Choose a month, year or custom range up to one year. You can further narrow the transaction list before exporting."),
    step("export", "financials", "financial-export", "Export financial records", "Export CSV downloads the currently filtered transactions when there are matching rows.", undefined, "financial-transactions"),
  ] },
  { id: "website", title: "Website integrations", access: "manager", steps: [
    step("connection", "catalog", "catalog-connections", "Manage website access", "Create one website connection per site and choose its Commerce storefront and brand. Copy each key when issued and store it on the website server. Revoking one key leaves the other permission intact. Disabling the connection suspends both."),
    step("leads", "settings", "settings-lead-capture", "Collect website inquiries", "Enable the public contact form when you are ready to share it. Submitted inquiries appear in Leads."),
  ] },
  { id: "team", title: "Employees, permissions and billing", steps: [
    step("employees", "employees", "employee-directory", "Manage employee records", "Employee records can be assigned to jobs. To give someone workspace access, the owner manages invitations and roles from Settings.", "manager"),
    step("team", "settings", "settings-team", "Manage workspace access", "The workspace owner manages invitations and roles. Access to management controls depends on your active workspace role.", "owner"),
    step("billing", "settings", "settings-billing", "Review your subscription", "Check your current plan and usage. Only the workspace owner can manage billing."),
  ] },
]

export const consumerModules: Module[] = [
  { id: "perks", title: "Consumer accounts and My Perks", steps: [
    step("profile", "profile", "perks-profile", "Set up your consumer profile", "Save a display name in Profile. You can use My Perks with your Coffeeshop account without a business workspace."),
    step("join", "wallet", "perks-join", "Join a participating merchant", "Use the merchant slug the business shared, add a referral code if you have one, and consent to purchase matching with your verified email."),
    step("balance", "wallet", "perks-wallet", "Check your rewards balance", "Wallet shows a separate balance for each business you joined. View details shows point activity, expiration and redemptions."),
    step("claim", "wallet", "perks-wallet", "Claim points for an eligible purchase", "Open View details for the merchant. Under Test purchase history, choose Claim points for a qualifying purchase matched to your verified email. Arbitrary receipt uploads do not earn points."),
    step("offers", "offers", "perks-offers", "Discover and redeem offers", "Browse businesses that opted into discovery and review the merchant, point cost and expiry. A free perk costs zero points, but may still require a confirmed purchase. Eligible members can choose Redeem offer and review it in Redemption history."),
    step("receipts", "receipts", "perks-receipt", "Capture and organize receipts", "Take a photo or choose an image, then enter the merchant, date and amount. Use Receipt history to review and correct your records. Arbitrary receipt uploads do not earn points."),
  ] },
]
