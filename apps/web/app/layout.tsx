import type { Metadata } from "next"
import { themeScript } from "./lib/theme-script"
import "./globals.css"

import localFont from "next/font/local"

const geist = localFont({
  variable: "--font-plex-sans",
  src: "../node_modules/next/dist/next-devtools/server/font/geist-latin.woff2",
  weight: "100 900",
  display: "swap",
})

const plexMono = localFont({
  variable: "--font-plex-mono",
  src: "../node_modules/next/dist/next-devtools/server/font/geist-mono-latin.woff2",
  weight: "100 900",
  display: "swap",
})

export const metadata: Metadata = {
  title: {
    default: "CoffeeShopCRM",
    template: "%s | CoffeeShopCRM",
  },
  description:
    "Manage customers, leads, estimates, jobs, and business operations with CoffeeShopCRM.",
}

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html
      lang="en"
      suppressHydrationWarning
      className={`${geist.variable} ${plexMono.variable} h-full antialiased`}>
      <head>
        <script dangerouslySetInnerHTML={{ __html: themeScript }} />
      </head>

      <body className="flex min-h-full flex-col">{children}</body>
    </html>
  )
}
