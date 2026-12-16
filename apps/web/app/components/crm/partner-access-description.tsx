import type { Database } from "@coffeeshopcrm/database"

export type SubscriptionAccess =
  Database["public"]["Functions"]["get_organization_subscription_access"]["Returns"][number]

export function PartnerAccessDescription({ access }: { access: SubscriptionAccess }) {
  return (
    <>
      {access.managed_partner_access && (
        <p className="text-sm text-muted">
          Coffeeshop access is included in your Third Generation Studios (TGS)
          agreement at no additional CRM subscription charge.
        </p>
      )}
      {access.legacy_benefit_level !== "standard" && (
        <p className="text-sm text-muted">
          {access.legacy_benefit_level === "partner_plus"
            ? "Legacy Partner+ capacity benefits apply."
            : "Legacy Partner capacity benefits apply."}
        </p>
      )}
      {!access.managed_partner_access && access.paid_upgrades_blocked && (
        <p className="text-sm text-muted">
          Managed Partner access is scheduled. New paid upgrades are unavailable.
        </p>
      )}
    </>
  )
}
