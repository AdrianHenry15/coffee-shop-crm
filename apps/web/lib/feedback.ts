
export const FEEDBACK_CATEGORIES = [
  "bug_report",
  "feature_request",
  "improvement",
  "general",
] as const

export const FEEDBACK_STATUSES = [
  "submitted",
  "under_review",
  "planned",
  "in_progress",
  "resolved",
  "closed",
] as const

export const FEEDBACK_PRIORITIES = [
  "low",
  "normal",
  "high",
  "urgent",
] as const

export type FeedbackCategory =
  (typeof FEEDBACK_CATEGORIES)[number]

export type FeedbackStatus =
  (typeof FEEDBACK_STATUSES)[number]

export type FeedbackPriority =
  (typeof FEEDBACK_PRIORITIES)[number]

export type FeedbackActionState = {
  success: boolean
  message: string
}

export const FEEDBACK_CATEGORY_LABELS: Record<
  FeedbackCategory,
  string
> = {
  bug_report: "Bug report",
  feature_request: "Feature request",
  improvement: "Improvement",
  general: "General feedback",
}

export const FEEDBACK_STATUS_LABELS: Record<
  FeedbackStatus,
  string
> = {
  submitted: "Submitted",
  under_review: "Under review",
  planned: "Planned",
  in_progress: "In progress",
  resolved: "Resolved",
  closed: "Closed",
}

export const FEEDBACK_PRIORITY_LABELS: Record<
  FeedbackPriority,
  string
> = {
  low: "Low",
  normal: "Normal",
  high: "High",
  urgent: "Urgent",
}

export const FEEDBACK_TITLE_MAX_LENGTH = 150
export const FEEDBACK_DESCRIPTION_MAX_LENGTH = 5000

export function isFeedbackCategory(
  value: unknown,
): value is FeedbackCategory {
  return FEEDBACK_CATEGORIES.some(
    (category) => category === value,
  )
}

export function isFeedbackStatus(
  value: unknown,
): value is FeedbackStatus {
  return FEEDBACK_STATUSES.some(
    (status) => status === value,
  )
}

export function isFeedbackPriority(
  value: unknown,
): value is FeedbackPriority {
  return FEEDBACK_PRIORITIES.some(
    (priority) => priority === value,
  )
}
