import type { Database } from "@coffeeshopcrm/database"
import {
  PartnerAccessDescription,
  type SubscriptionAccess,
} from "./partner-access-description"

type SubscriptionUsage =
  Database["public"]["Functions"]["get_organization_subscription_usage"]["Returns"][number]

type Props = {
  usage: SubscriptionUsage[]
  access: SubscriptionAccess
}

const resourceLabels: Record<string, string> = {
  members: "Team Members",
  customers: "Customers",
  leads: "Active Leads",
  estimates: "Estimates This Month",
  jobs: "Jobs This Month",
}

const catalogResources = [
  ["catalog_templates", "Catalog templates"],
  ["catalog_versions_per_template", "Versions per template"],
  ["catalog_items", "Catalog items"],
  ["catalog_image_slots", "Image slots"],
  ["catalog_sections_per_item", "Sections per item"],
] as const

const formatCount = new Intl.NumberFormat("en-US")

export function OrganizationSubscription({ usage, access }: Props) {
  const subscription = usage[0]

  if (!subscription) {
    return null
  }

  const hasPartnerAccess =
    access.managed_partner_access || access.legacy_benefit_level !== "standard"
  const nativeStatus = subscription.subscription_status.replaceAll("_", " ")

  return (
    <section className="space-y-6 rounded-xl border border-border bg-surface p-6">
      <div>
        <h2 className="font-mono text-lg font-semibold text-foreground">
          Subscription
        </h2>

        <p className="mt-1 text-sm text-muted">
          Your workspace access and effective resource limits.
        </p>
      </div>

      <div className="flex flex-wrap items-center justify-between gap-4 rounded-lg border border-border bg-surface-secondary p-4">
        <div className="space-y-1">
          <p className="font-mono text-xs font-medium uppercase tracking-wide text-muted">
            {hasPartnerAccess ? "Current access" : "Current plan"}
          </p>

          <p className="font-mono text-xl font-semibold text-foreground">
            {hasPartnerAccess ? "Partner" : subscription.plan_name}
          </p>
          <PartnerAccessDescription access={access} />
        </div>

        {hasPartnerAccess ? (
          <p className="text-sm text-muted">
            CRM subscription: {subscription.plan_name} ({nativeStatus})
          </p>
        ) : (
          <span className="rounded-full border border-border bg-surface px-3 py-1 text-xs font-medium capitalize text-foreground">
            {nativeStatus}
          </span>
        )}
      </div>

      {access.capacity_available ? (
        <>
          <div className="space-y-5">
            <div>
              <h3 className="font-mono text-sm font-semibold text-foreground">
                Resource usage
              </h3>

              <p className="mt-1 text-xs text-muted">
                Track your usage against your workspace limits. Estimate and job
                creation allowances reset on the first day of each month at
                00:00 UTC.
              </p>
            </div>

            {usage.map((item) => {
              const percentage =
                item.resource_limit === null
                  ? 0
                  : item.resource_limit === 0
                    ? 100
                    : Math.max(
                        0,
                        Math.min((item.used / item.resource_limit) * 100, 100),
                      )

              const isUnlimited = item.resource_limit === null

              const isFull = !isUnlimited && item.used >= item.resource_limit

              const isWarning = !isUnlimited && !isFull && percentage >= 80

              return (
                <div key={item.resource} className="space-y-2">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <span className="text-sm font-medium text-foreground">
                      {resourceLabels[item.resource] ?? item.resource}
                    </span>

                    <span className="font-mono text-xs font-medium text-muted">
                      {formatCount.format(item.used)} /{" "}
                      {isUnlimited
                        ? "Unlimited"
                        : formatCount.format(item.resource_limit)}
                      {isFull
                        ? " · Limit reached"
                        : isWarning
                          ? " · Near limit"
                          : ""}
                    </span>
                  </div>

                  {!isUnlimited && item.resource_limit > 0 && (
                    <div
                      role="progressbar"
                      aria-label={`${resourceLabels[item.resource] ?? item.resource} usage`}
                      aria-valuemin={0}
                      aria-valuemax={item.resource_limit}
                      aria-valuenow={Math.min(
                        Math.max(item.used, 0),
                        item.resource_limit,
                      )}
                      className="h-2 overflow-hidden rounded-full bg-surface-secondary">
                      <div
                        className="h-full rounded-full bg-primary transition-all"
                        style={{ width: `${percentage}%` }}
                      />
                    </div>
                  )}

                  {isUnlimited && (
                    <p className="text-xs text-muted">
                      No usage limit for this resource.
                    </p>
                  )}
                </div>
              )
            })}
          </div>
          <div className="space-y-3 border-t border-border pt-5">
            <h3 className="font-mono text-sm font-semibold text-foreground">
              Catalog limits
            </h3>
            <dl className="space-y-2">
              {catalogResources.map(([key, label]) => (
                <div
                  key={key}
                  className="flex flex-wrap justify-between gap-x-4 text-sm">
                  <dt className="text-foreground">{label}</dt>
                  <dd className="font-mono text-muted">
                    {formatCount.format(access[key])}
                  </dd>
                </div>
              ))}
            </dl>
          </div>
        </>
      ) : (
        <p className="text-sm text-muted">
          Resource capacity is unavailable while your CRM subscription is
          inactive.
        </p>
      )}
    </section>
  )
}
