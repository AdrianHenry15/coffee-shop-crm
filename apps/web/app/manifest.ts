import type { MetadataRoute } from "next"

export default function manifest(): MetadataRoute.Manifest {
  return {
    name: "Coffeeshop",
    short_name: "Coffeeshop",
    start_url: "/",
    display: "standalone",
    icons: [{ src: "/branding/icons/app-icon-minimal.png", sizes: "any", type: "image/png" }],
  }
}
