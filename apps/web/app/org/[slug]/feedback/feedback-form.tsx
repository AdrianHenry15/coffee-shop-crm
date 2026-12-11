"use client"

import { useActionState, useState } from "react"

import {
  feedbackButton,
  feedbackField,
  FeedbackFormMessage,
  initialFeedbackActionState,
} from "@/app/components/feedback/feedback-form-ui"
import {
  FEEDBACK_CATEGORIES,
  FEEDBACK_CATEGORY_LABELS,
  FEEDBACK_DESCRIPTION_MAX_LENGTH,
  FEEDBACK_TITLE_MAX_LENGTH,
  type FeedbackActionState,
} from "@/lib/feedback"

import { createFeedback } from "./actions"

const emptyDraft = { category: "", title: "", description: "" }

export function FeedbackForm({ slug }: { slug: string }) {
  const [draft, setDraft] = useState(emptyDraft)
  const [state, action, pending] = useActionState<FeedbackActionState, FormData>(
    async (previousState, formData) => {
      const result = await createFeedback(previousState, formData)

      if (result.success) setDraft(emptyDraft)

      return result
    },
    initialFeedbackActionState,
  )

  return (
    <form
      action={action}
      // Keep controlled selections when a server action returns an error.
      onReset={(event) => event.preventDefault()}
      aria-labelledby="feedback-submit-heading"
      className="space-y-2"
    >
      <input type="hidden" name="slug" value={slug} />
      <fieldset disabled={pending} className="min-w-0 space-y-4">
        <label className="block space-y-1.5 text-sm font-medium">
          <span className="block">Category</span>
          <select
            name="category"
            required
            value={draft.category}
            onChange={(event) => setDraft({ ...draft, category: event.target.value })}
            className={feedbackField}
          >
            <option value="" disabled>Choose a category</option>
            {FEEDBACK_CATEGORIES.map((category) => (
              <option key={category} value={category}>
                {FEEDBACK_CATEGORY_LABELS[category]}
              </option>
            ))}
          </select>
        </label>
        <label className="block space-y-1.5 text-sm font-medium">
          <span className="block">Title</span>
          <input
            name="title"
            required
            maxLength={FEEDBACK_TITLE_MAX_LENGTH}
            value={draft.title}
            onChange={(event) => setDraft({ ...draft, title: event.target.value })}
            className={feedbackField}
          />
        </label>
        <label className="block space-y-1.5 text-sm font-medium">
          <span className="block">Description</span>
          <textarea
            name="description"
            required
            rows={5}
            maxLength={FEEDBACK_DESCRIPTION_MAX_LENGTH}
            aria-describedby="feedback-description-hint"
            value={draft.description}
            onChange={(event) => setDraft({ ...draft, description: event.target.value })}
            className={`${feedbackField} resize-y`}
          />
        </label>
        <p id="feedback-description-hint" className="text-sm text-muted">
          Include what happened or what would help. Leave out passwords and customer information.
        </p>
        <button type="submit" className={feedbackButton}>
          Submit feedback
        </button>
      </fieldset>
      <FeedbackFormMessage state={state} pending={pending} pendingMessage="Submitting feedback…" />
    </form>
  )
}
