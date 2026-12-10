import type { FeedbackActionState } from "@/lib/feedback"

export const initialFeedbackActionState: FeedbackActionState = {
  success: false,
  message: "",
}

export const feedbackField =
  "w-full min-w-0 rounded-md border border-muted bg-background px-3 py-2 text-sm text-foreground focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary"

export const feedbackButton =
  "rounded-md bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground hover:opacity-90 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary disabled:opacity-60"

export function FeedbackFormMessage({
  state,
  pending,
  pendingMessage,
}: {
  state: FeedbackActionState
  pending: boolean
  pendingMessage: string
}) {
  return (
    <>
      <p role="status" className="text-sm text-primary">
        {pending ? pendingMessage : state.success ? state.message : ""}
      </p>
      <p role="alert" className="text-sm font-medium text-foreground">
        {!pending && !state.success ? state.message : ""}
      </p>
    </>
  )
}
