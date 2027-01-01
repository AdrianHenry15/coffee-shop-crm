export function safeImage(value: unknown) {
  if (typeof value !== "string") return undefined

  try {
    const url = new URL(value)

    if (
      url.protocol === "https:" &&
      !url.username &&
      !url.password &&
      (
        url.hostname === "printify.com" ||
        url.hostname.endsWith(".printify.com")
      )
    ) {
      return url.href
    }
  } catch {
    return undefined
  }

  return undefined
}
