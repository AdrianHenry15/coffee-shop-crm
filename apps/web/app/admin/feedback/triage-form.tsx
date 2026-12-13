"use client"

import { useActionState, useState } from "react"

import {
  feedbackButton,
  feedbackField,
  FeedbackFormMessage,
  initialFeedbackActionState,
} from "@/app/components/feedback/feedback-form-ui"
import {
  FEEDBACK_PRIORITIES,
  FEEDBACK_PRIORITY_LABELS,
  FEEDBACK_STATUSES,
  FEEDBACK_STATUS_LABELS,
  type FeedbackPriority,
  type FeedbackStatus,
  type FeedbackActionState,
} from "@/lib/feedback"

import { updateFeedback } from "./actions"

export function TriageForm({
  id,
  headingId,
  status,
  priority,
}: {
  id: string
  headingId: string
  status: FeedbackStatus
  priority: FeedbackPriority
}) {
  const [draft, setDraft] = useState<{ status?: string; priority?: string }>({})
  const [state, action, pending] = useActionState<FeedbackActionState, FormData>(
    async (previousState, formData) => {
      const result = await updateFeedback(previousState, formData)

      if (result.success) setDraft({})

      return result
    },
    initialFeedbackActionState,
  )

  return (
    <form
      action={action}
      // Keep controlled selections when a server action returns an error.
      onReset={(event) => event.preventDefault()}
      aria-labelledby={headingId}
      className="space-y-2 border-t border-border pt-4"
    >
      <input type="hidden" name="id" value={id} />
      <fieldset disabled={pending} className="grid min-w-0 items-end gap-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_auto]">
        <label className="block space-y-1.5 text-sm font-medium">
          <span className="block">Status</span>
          <select
            name="status"
            value={draft.status ?? status}
            onChange={(event) => setDraft({ ...draft, status: event.target.value })}
            className={feedbackField}
          >
            {FEEDBACK_STATUSES.map((option) => (
              <option key={option} value={option}>
                {FEEDBACK_STATUS_LABELS[option]}
              </option>
            ))}
          </select>
        </label>
        <label className="block space-y-1.5 text-sm font-medium">
          <span className="block">Priority</span>
          <select
            name="priority"
            value={draft.priority ?? priority}
            onChange={(event) => setDraft({ ...draft, priority: event.target.value })}
            className={feedbackField}
          >
            {FEEDBACK_PRIORITIES.map((option) => (
              <option key={option} value={option}>
                {FEEDBACK_PRIORITY_LABELS[option]}
              </option>
            ))}
          </select>
        </label>
        <button type="submit" className={feedbackButton}>
          Save changes
        </button>
      </fieldset>
      <FeedbackFormMessage state={state} pending={pending} pendingMessage="Saving feedback…" />
    </form>
  )
}
