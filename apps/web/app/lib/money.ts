export function toCents(amount: string) {
  if (!/^\d{1,8}(\.\d{1,2})?$/.test(amount)) return null
  const [whole, fraction = ""] = amount.split(".")
  return String(Number(whole) * 100 + Number(fraction.padEnd(2, "0")))
}

export function dollars(cents: string | number | bigint) {
  const amount = BigInt(cents)
  const zero = BigInt(0)
  const magnitude = amount < zero ? -amount : amount
  return (amount < zero ? "-$" : "$") + (magnitude / BigInt(100)).toLocaleString("en-US")
    + "." + String(magnitude % BigInt(100)).padStart(2, "0")
}

export function shortDate(date: string) {
  return new Date(date.slice(0, 10) + "T00:00:00Z").toLocaleDateString("en-US", {
    timeZone: "UTC", month: "short", day: "numeric", year: "numeric",
  })
}
