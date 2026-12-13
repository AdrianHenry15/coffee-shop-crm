const PAGE_SIZE = 20
const MAX_PAGE = 10_000

export function getFeedbackPage(value: string | string[] | undefined) {
  const requested = typeof value === "string" && /^\d+$/.test(value)
    ? Number(value)
    : 1
  const page = requested >= 1 && requested <= MAX_PAGE ? requested : 1
  const start = (page - 1) * PAGE_SIZE

  // PostgREST ranges are inclusive. The extra row tells us if there is more.
  return { page, start, end: start + PAGE_SIZE }
}

export function sliceFeedbackPage<T>(rows: T[], page: number) {
  return {
    rows: rows.slice(0, PAGE_SIZE),
    hasMore: rows.length > PAGE_SIZE && page < MAX_PAGE,
  }
}
