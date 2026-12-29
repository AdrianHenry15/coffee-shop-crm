const RETRY_DELAYS = [50, 100, 200, 400] as const

export function isCatalogLockContention(error: unknown): boolean {
  return (
    typeof error === "object" &&
    error !== null &&
    "code" in error &&
    error.code === "55P03"
  )
}

/**
 * Retry a single database mutation after confirmed lock contention.
 *
 * Do not wrap Storage API calls, entire server actions,
 * or workflows containing multiple committed mutations.
 *
 * Revision conflicts, permission failures, quota errors,
 * and ambiguous network failures must not be retried.
 */
export async function retryCatalogLock<
  T extends { error: unknown },
>(
  operation: () => PromiseLike<T>,
): Promise<T> {
  for (const delay of RETRY_DELAYS) {
    const result = await operation()

    if (!isCatalogLockContention(result.error)) {
      return result
    }

    await new Promise<void>((resolve) => {
      setTimeout(resolve, delay)
    })
  }

  return await operation()
}
