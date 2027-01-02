import { createHash, timingSafeEqual } from "node:crypto"

export type CommerceCheckoutScope = Readonly<{
  organizationId: string
  storefrontId: string
  providerAccountRef: string
}>

type CheckoutAuthorization =
  | { ok: true; scope: CommerceCheckoutScope }
  | { ok: false; status: 401 | 503 }

export function authorizeCommerceCheckout(
  authorization: string | null,
  env: Record<string, string | undefined>,
  isCommerceUuid: (value: unknown) => value is string,
): CheckoutAuthorization {
  if (
    (env.COMMERCE_PAYMENT_ENVIRONMENT ?? "test") !== "test" ||
    env.COMMERCE_CHECKOUT_ENABLED !== "true" ||
    env.COMMERCE_STRIPE_ENABLED !== "true"
  ) {
    return { ok: false, status: 503 }
  }

  const keyHash = env.COMMERCE_CHECKOUT_API_KEY_HASH
  const organizationId = env.COMMERCE_CHECKOUT_ORGANIZATION_ID
  const storefrontId = env.COMMERCE_CHECKOUT_STOREFRONT_ID
  const providerAccountRef = env.COMMERCE_STRIPE_TEST_ACCOUNT_ID

  if (
    !keyHash ||
    !/^[a-f0-9]{64}$/.test(keyHash) ||
    !isCommerceUuid(organizationId) ||
    !isCommerceUuid(storefrontId) ||
    !providerAccountRef ||
    !/^acct_[a-zA-Z0-9]+$/.test(providerAccountRef)
  ) {
    return { ok: false, status: 503 }
  }

  const match = /^Bearer (commerce_test_[a-f0-9]{64})$/.exec(
    authorization ?? "",
  )

  if (!match) {
    return { ok: false, status: 401 }
  }

  const actual = createHash("sha256")
    .update(match[1])
    .digest()

  const expected = Buffer.from(keyHash, "hex")

  if (!timingSafeEqual(actual, expected)) {
    return { ok: false, status: 401 }
  }

  return {
    ok: true,
    scope: {
      organizationId: organizationId.toLowerCase(),
      storefrontId: storefrontId.toLowerCase(),
      providerAccountRef,
    },
  }
}
