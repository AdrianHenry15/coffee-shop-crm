import "server-only"
import { createHash } from "node:crypto"
import { catalogJson, IMAGE_URL_LIFETIME } from "../../catalog/website-api"
import { createAdminClient } from "../../supabase/admin"
import { safeImage } from "../mockup"

type Feed = {
  retryAfter?: number
  storefront: { name: string; slug: string; brand: string; currency: string }
  products: {
    name: string
    slug: string
    summary: string | null
    image: string | null
    variants: { id: string; name: string; priceCents: number; fulfillmentType: string; mockup: string | null }[]
  }[]
}

export async function readProducts(request: Request, slug?: string) {
  const key = /^Bearer (commerce_read_[a-f0-9]{64})$/.exec(
    request.headers.get("authorization") ?? "",
  )
  const unauthorized = () => {
    const response = catalogJson({ error: "Invalid merchandise credentials." }, 401)
    response.headers.set("WWW-Authenticate", 'Bearer realm="commerce"')
    return response
  }
  if (!key) return unauthorized()

  const page = new URL(request.url).searchParams.get("page") ?? "1"
  if (!/^[1-9]\d{0,3}$/.test(page) || Number(page) > 1000 ||
      (slug !== undefined && (slug.length > 120 || !/^[a-z0-9]+(-[a-z0-9]+)*$/.test(slug)))) {
    return catalogJson({ error: "Invalid product query." }, 400)
  }

  try {
    const admin = createAdminClient()
    const { data, error } = await admin.rpc("commerce_read_products", {
      p_key_hash: createHash("sha256").update(key[1]).digest("hex"),
      p_slug: slug ?? null,
      p_offset: slug ? 0 : (Number(page) - 1) * 20,
    })
    if (error) throw error
    if (!data) return unauthorized()
    const feed = data as Feed
    if (feed.retryAfter) {
      const response = catalogJson({ error: "Request limit reached." }, 429)
      response.headers.set("Retry-After", String(feed.retryAfter))
      return response
    }
    if (slug && !feed.products.length) return catalogJson({ error: "Product not found." }, 404)

    const rows = feed.products.slice(0, 20)
    const paths = rows.flatMap(row => row.image ? [row.image] : [])
    const signed = new Map<string, string>()
    if (paths.length) {
      const { data: images, error: failure } = await admin.storage
        .from("catalog-images").createSignedUrls(paths, IMAGE_URL_LIFETIME)
      if (failure) throw failure
      for (const image of images ?? []) {
        if (image.path && image.signedUrl && !image.error) signed.set(image.path, image.signedUrl)
      }
    }
    const products = rows.map(row => ({
      name: row.name,
      slug: row.slug,
      summary: row.summary,
      image: (row.image && signed.get(row.image)) ||
        row.variants.map(variant => safeImage(variant.mockup)).find(Boolean) || null,
      variants: row.variants.map(({ id, name, priceCents, fulfillmentType, mockup }) => ({
        id, name, priceCents, fulfillmentType, available: true, image: safeImage(mockup) ?? null,
      })),
    }))
    const metadata = { storefront: feed.storefront, imageUrlsExpireIn: IMAGE_URL_LIFETIME }
    return catalogJson(slug
      ? { ...metadata, product: products[0] }
      : { ...metadata, products, pagination: { page: Number(page), hasMore: feed.products.length > 20 } })
  } catch {
    return catalogJson({ error: "Merchandise temporarily unavailable." }, 503)
  }
}
