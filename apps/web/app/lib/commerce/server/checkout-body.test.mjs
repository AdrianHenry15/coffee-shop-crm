import test from "node:test"
import assert from "node:assert/strict"

import {
  readCheckoutBody,
  MAX_CHECKOUT_BODY_BYTES,
} from "./checkout-body.ts"

function request(body, headers = {}, signal) {
  return new Request(
    "http://localhost/api/commerce/v1/checkout",
    {
      method: "POST",
      headers: {
        "content-type": "application/json",
        ...headers,
      },
      body,
      duplex: "half",
      signal,
    },
  )
}

async function expectStatus(req, status) {
  assert.deepEqual(
    await readCheckoutBody(req),
    { ok: false, status },
  )
}

test("valid JSON body accepted", async () => {
  assert.deepEqual(
    await readCheckoutBody(request('{"quantity":1}')),
    { ok: true, value: { quantity: 1 } },
  )
})

test("JSON content type with charset accepted", async () => {
  const result = await readCheckoutBody(
    request("{}", {
      "content-type": "application/json; charset=utf-8",
    }),
  )

  assert.equal(result.ok, true)
})

test("unsupported content type rejected", async () => {
  await expectStatus(
    request("{}", { "content-type": "text/plain" }),
    415,
  )
})

test("compressed request rejected", async () => {
  await expectStatus(
    request("{}", { "content-encoding": "gzip" }),
    415,
  )
})

test("malformed JSON rejected", async () => {
  await expectStatus(request("{"), 400)
})

test("empty body rejected", async () => {
  await expectStatus(request(""), 400)
})

test("missing body rejected", async () => {
  await expectStatus(request(null), 400)
})

test("invalid UTF-8 rejected", async () => {
  await expectStatus(
    request(new Uint8Array([0xff, 0xfe])),
    400,
  )
})

test("exact 4096 byte boundary accepted", async () => {
  const body = JSON.stringify(
    "a".repeat(MAX_CHECKOUT_BODY_BYTES - 2),
  )

  assert.equal(Buffer.byteLength(body), 4096)

  const result = await readCheckoutBody(request(body))
  assert.equal(result.ok, true)
})

test("oversized declared body rejected", async () => {
  await expectStatus(
    request("{}", { "content-length": "4097" }),
    413,
  )
})

test("oversized actual body rejected", async () => {
  await expectStatus(
    request("a".repeat(4097)),
    413,
  )
})

test("incorrect declared length rejected", async () => {
  await expectStatus(
    request("{}", { "content-length": "1" }),
    400,
  )
})

test("malformed declared length rejected", async () => {
  await expectStatus(
    request("{}", { "content-length": "invalid" }),
    400,
  )
})

test("streamed body cannot bypass size limit", async () => {
  const stream = new ReadableStream({
    start(controller) {
      controller.enqueue(new Uint8Array(2048))
      controller.enqueue(new Uint8Array(2049))
      controller.close()
    },
  })

  await expectStatus(request(stream), 413)
})

test("previously consumed request rejected", async () => {
  const req = request("{}")
  await req.text()
  await expectStatus(req, 400)
})

test("slow request stream times out", async () => {
  let cancelled = false

  const stream = new ReadableStream({
    cancel() {
      cancelled = true
    },
  })

  const result = await readCheckoutBody(
    request(stream),
    25,
  )

  assert.deepEqual(result, {
    ok: false,
    status: 408,
  })

  assert.equal(cancelled, true)
})

test("aborted request rejected", async () => {
  const controller = new AbortController()
  controller.abort()

  await expectStatus(
    request("{}", {}, controller.signal),
    400,
  )
})

test("abort during streaming cancels reader", async () => {
  const controller = new AbortController()

  const stream = new ReadableStream({})

  const pending = readCheckoutBody(
    request(stream, {}, controller.signal),
  )

  controller.abort()

  assert.deepEqual(await pending, {
    ok: false,
    status: 400,
  })
})
