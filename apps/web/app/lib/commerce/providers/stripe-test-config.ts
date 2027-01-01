export function validateCommerceStripeTestConfig(
  secretKey: string | undefined,
  accountRef: string | undefined,
): {
  secretKey: string
  accountRef: string
} {
  if (
    !secretKey ||
    !/^sk_test_[a-zA-Z0-9]+$/.test(secretKey)
  ) {
    throw new Error(
      "Commerce requires a dedicated Stripe test secret key",
    )
  }

  if (
    !accountRef ||
    !/^acct_[a-zA-Z0-9]+$/.test(accountRef)
  ) {
    throw new Error(
      "Commerce requires a configured Stripe account",
    )
  }

  return { secretKey, accountRef }
}
