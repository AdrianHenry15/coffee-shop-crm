export const MAX_CHECKOUT_BODY_BYTES = 4096
export const CHECKOUT_BODY_TIMEOUT_MS = 5000

export type CheckoutBodyResult =
  | { ok: true; value: unknown }
  | { ok: false; status: 400 | 408 | 413 | 415 }

export async function readCheckoutBody(
  request: Request,
  timeoutMs = CHECKOUT_BODY_TIMEOUT_MS,
): Promise<CheckoutBodyResult> {
  const contentType = request.headers
    .get("content-type")
    ?.split(";")[0]
    .trim()
    .toLowerCase()

  if (contentType !== "application/json") {
    return { ok: false, status: 415 }
  }

  const encoding = request.headers.get("content-encoding")

  if (encoding && encoding.toLowerCase() !== "identity") {
    return { ok: false, status: 415 }
  }

  const length = request.headers.get("content-length")

  if (length !== null) {
    if (!/^\d+$/.test(length)) {
      return { ok: false, status: 400 }
    }

    if (Number(length) > MAX_CHECKOUT_BODY_BYTES) {
      return { ok: false, status: 413 }
    }
  }

  if (request.bodyUsed || request.signal.aborted) {
    return { ok: false, status: 400 }
  }

  const reader = request.body?.getReader()

  if (!reader) {
    return { ok: false, status: 400 }
  }

  const chunks: Uint8Array[] = []
  let size = 0
  let timedOut = false
  let aborted = false

  function cancel() {
    void reader?.cancel().catch(() => {})
  }

  function onAbort() {
    aborted = true
    cancel()
  }

  const timer = setTimeout(() => {
    timedOut = true
    cancel()
  }, timeoutMs)

  request.signal.addEventListener("abort", onAbort, {
    once: true,
  })

  try {
    while (true) {
      const { done, value } = await reader.read()

      if (timedOut) {
        return { ok: false, status: 408 }
      }

      if (aborted) {
        return { ok: false, status: 400 }
      }

      if (done) break

      size += value.byteLength

      if (size > MAX_CHECKOUT_BODY_BYTES) {
        cancel()
        return { ok: false, status: 413 }
      }

      chunks.push(value)
    }

    if (length !== null && Number(length) !== size) {
      return { ok: false, status: 400 }
    }

    const decoded = new TextDecoder(
      "utf-8",
      { fatal: true },
    ).decode(Buffer.concat(chunks))

    return {
      ok: true,
      value: JSON.parse(decoded),
    }
  } catch {
    return {
      ok: false,
      status: timedOut ? 408 : 400,
    }
  } finally {
    clearTimeout(timer)
    request.signal.removeEventListener("abort", onAbort)
    reader.releaseLock()
  }
}
