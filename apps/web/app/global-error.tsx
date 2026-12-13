"use client"

import { ErrorScreen } from "./components/crm/ui/error-screen"
import { themeScript } from "./lib/theme-script"
import "./globals.css"

export default function GlobalError({ retry }: { retry: () => void }) {
  return (
    <html lang="en" suppressHydrationWarning className="antialiased">
      <head>
        <title>Couldn’t load the page | Coffeeshop</title>
        <script dangerouslySetInnerHTML={{ __html: themeScript }} />
      </head>
      <body>
        <ErrorScreen kind="error" retry={retry} />
      </body>
    </html>
  )
}
