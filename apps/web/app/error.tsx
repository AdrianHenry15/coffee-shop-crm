"use client"

import { ErrorScreen } from "./components/crm/ui/error-screen"

export default function Error({ retry }: { retry: () => void }) {
  return <ErrorScreen kind="error" retry={retry} />
}
