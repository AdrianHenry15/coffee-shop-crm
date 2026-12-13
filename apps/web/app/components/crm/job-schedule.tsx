"use client"

import { toZonedTime } from "date-fns-tz"
import Link from "next/link"
import { useId, useState } from "react"

type Job = {
  id: string
  title: string
  status: string
  customerName: string
  scheduled_start: string
  scheduled_end: string | null
  assignedEmployees?: {
    id: string
    name: string
    status: string
  }[]
}

type Props = {
  slug: string
  timezone: string
  jobs: Job[]
}

const statusLabels: Record<string, string> = {
  scheduled: "Scheduled",
  in_progress: "In Progress",
  completed: "Completed",
  canceled: "Canceled",
}

function startOfWeek(date: Date) {
  const result = new Date(date)

  result.setHours(0, 0, 0, 0)

  const day = (result.getDay() + 6) % 7

  result.setDate(result.getDate() - day)

  return result
}

function formatDate(date: Date) {
  return date.toLocaleDateString("en-US", {
    month: "short",
    day: "numeric",
  })
}

function formatTime(value: string, timezone: string) {
  return new Intl.DateTimeFormat("en-US", {
    timeZone: timezone,
    hour: "numeric",
    minute: "2-digit",
  }).format(new Date(value))
}

function getDateKey(date: Date) {
  const year = date.getFullYear()
  const month = String(date.getMonth() + 1).padStart(2, "0")
  const day = String(date.getDate()).padStart(2, "0")

  return `${year}-${month}-${day}`
}

export function JobSchedule({ slug, timezone, jobs }: Props) {
  const today = toZonedTime(new Date(), timezone)
  const dateSelectId = useId()
  const [weekStart, setWeekStart] = useState(() =>
    startOfWeek(today),
  )
  const [selectedDayIndex, setSelectedDayIndex] = useState(
    () => (today.getDay() + 6) % 7,
  )
  function changeWeek(amount: number) {
    setWeekStart((current) => {
      const next = new Date(current)
      next.setDate(next.getDate() + amount * 7)
      return next
    })
  }

  const days = Array.from({ length: 7 }, (_, index) => {
    const date = new Date(weekStart)
    date.setDate(date.getDate() + index)
    return date
  })

  const weekEnd = days[6]
  const weekJobs = days.map((day) =>
    jobs
      .filter(
        (job) =>
          getDateKey(toZonedTime(job.scheduled_start, timezone)) === getDateKey(day),
      )
      .sort(
        (a, b) =>
          new Date(a.scheduled_start).getTime() -
          new Date(b.scheduled_start).getTime(),
      ),
  )
  const selectedJobs = weekJobs[selectedDayIndex]

  return (
    <section className="space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <p className="mb-2 font-mono text-xs font-medium uppercase tracking-widest text-primary">
            Weekly schedule
          </p>

          <h2 className="font-mono text-xl font-semibold text-foreground">
            {formatDate(weekStart)} –{" "}
            {weekEnd.toLocaleDateString("en-US", {
              month: "short",
              day: "numeric",
              year: "numeric",
            })}
          </h2>

          <p className="mt-1 text-sm text-muted">
            View and manage scheduled customer jobs.
          </p>
        </div>

        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={() => changeWeek(-1)}
            aria-label="Previous week"
            className="rounded-lg border border-border bg-surface px-4 py-2 text-sm font-medium text-foreground transition-colors hover:bg-surface-secondary">
            ←
          </button>

          <button
            type="button"
            onClick={() => {
              const currentDay = toZonedTime(new Date(), timezone)
              setWeekStart(startOfWeek(currentDay))
              setSelectedDayIndex((currentDay.getDay() + 6) % 7)
            }}
            className="rounded-lg border border-border bg-surface px-4 py-2 text-sm font-medium text-foreground transition-colors hover:bg-surface-secondary">
            Today
          </button>

          <button
            type="button"
            onClick={() => changeWeek(1)}
            aria-label="Next week"
            className="rounded-lg border border-border bg-surface px-4 py-2 text-sm font-medium text-foreground transition-colors hover:bg-surface-secondary">
            →
          </button>
        </div>
      </div>

      <div className="min-w-0 space-y-5 xl:hidden">
        <div className="space-y-2">
          <label htmlFor={dateSelectId} className="block text-sm font-medium text-foreground">
            Date
          </label>
          <select
            id={dateSelectId}
            value={selectedDayIndex}
            onChange={(event) => setSelectedDayIndex(Number(event.target.value))}
            className="min-h-11 w-full min-w-0 max-w-sm rounded-lg border border-border bg-surface px-3 py-2 text-sm text-foreground focus-visible:outline-2 focus-visible:outline-primary">
            {days.map((day, index) => (
              <option key={getDateKey(day)} value={index}>
                {day.toLocaleDateString("en-US", {
                  weekday: "long",
                  month: "short",
                  day: "numeric",
                })}
              </option>
            ))}
          </select>
        </div>

        <div className="space-y-3">
          <h3 className="font-mono text-sm font-semibold text-foreground">
            Appointments
          </h3>
          {selectedJobs.length === 0 && (
            <p className="rounded-lg border border-border p-4 text-sm text-muted">
              No jobs scheduled for this date.
            </p>
          )}
          {selectedJobs.map((job) => (
            <Link
              key={job.id}
              href={`/org/${slug}/jobs/${job.id}`}
              className="block min-w-0 space-y-2 rounded-xl border border-border bg-surface-secondary p-4 transition-colors hover:border-primary focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary">
              <p className="font-mono text-sm font-medium text-primary">
                <time dateTime={job.scheduled_start}>
                  {formatTime(job.scheduled_start, timezone)}
                </time>
                {job.scheduled_end && (
                  <>
                    {" – "}
                    <time dateTime={job.scheduled_end}>
                      {formatTime(job.scheduled_end, timezone)}
                    </time>
                  </>
                )}
              </p>
              <p className="wrap-break-word font-semibold text-foreground">
                {job.title}
              </p>
              <dl className="space-y-1 text-sm">
                <div>
                  <dt className="inline font-medium text-foreground">Customer </dt>
                  <dd className="inline wrap-break-word text-muted">{job.customerName}</dd>
                </div>
                <div>
                  <dt className="font-medium text-foreground">Assigned employees</dt>
                  {job.assignedEmployees?.length ? (
                    job.assignedEmployees.map((employee) => (
                      <dd key={employee.id} className="wrap-break-word text-muted">
                        {employee.name}
                        {employee.status !== "active" ? " (inactive)" : ""}
                      </dd>
                    ))
                  ) : (
                    <dd className="text-muted">Unassigned</dd>
                  )}
                </div>
              </dl>
              <span className="inline-block rounded-full bg-primary/10 px-2 py-1 text-xs font-medium text-primary">
                {statusLabels[job.status] ?? job.status}
              </span>
            </Link>
          ))}
        </div>
      </div>

      <div className="hidden overflow-x-auto pb-2 xl:block">
        <div className="grid min-w-192.5 grid-cols-7 gap-3">
          {days.map((day, index) => {
            const dayJobs = weekJobs[index]
            const isToday = getDateKey(day) === getDateKey(today)

            return (
              <div
                key={getDateKey(day)}
                className={`min-h-56 space-y-3 rounded-xl border p-3 ${
                  isToday
                    ? "border-primary bg-primary/5"
                    : "border-border bg-surface"
                }`}>
                <div className="border-b border-border pb-3">
                  <p
                    className={`font-mono text-xs font-medium uppercase ${
                      isToday ? "text-primary" : "text-muted"
                    }`}>
                    {day.toLocaleDateString("en-US", {
                      weekday: "short",
                    })}
                  </p>

                  <div className="mt-2 flex items-center justify-between gap-2">
                    <span
                      className={`font-mono text-xl font-semibold ${
                        isToday ? "text-primary" : "text-foreground"
                      }`}>
                      {day.getDate()}
                    </span>

                    {dayJobs.length > 0 && (
                      <span className="rounded-full bg-surface-secondary px-2 py-0.5 font-mono text-xs text-muted">
                        {dayJobs.length}
                      </span>
                    )}
                  </div>
                </div>

                <div className="space-y-2">
                  {dayJobs.length === 0 ? (
                    <p className="py-3 text-center text-xs text-muted">
                      No jobs
                    </p>
                  ) : (
                    dayJobs.map((job) => (
                      <Link
                        key={job.id}
                        href={`/org/${slug}/jobs/${job.id}`}
                        className="block space-y-2 rounded-lg border border-border bg-surface-secondary p-3 transition-colors hover:border-primary">
                        <p className="wrap-break-word text-xs font-semibold text-foreground">
                          {job.title}
                        </p>

                        <p className="font-mono text-xs text-primary">
                          {formatTime(job.scheduled_start, timezone)}
                        </p>

                        <p className="truncate text-xs text-muted">
                          {job.customerName}
                        </p>
                        {Boolean(job.assignedEmployees?.length) && (
                          <div className="space-y-1">
                            {job.assignedEmployees?.map((employee) => (
                              <p
                                key={employee.id}
                                className="wrap-break-word text-xs text-muted">
                                {employee.name}
                                {employee.status !== "active"
                                  ? " (inactive)"
                                  : ""}
                              </p>
                            ))}
                          </div>
                        )}

                        <span className="inline-block rounded-full bg-primary/10 px-2 py-1 text-[10px] font-medium text-primary">
                          {statusLabels[job.status] ?? job.status}
                        </span>
                      </Link>
                    ))
                  )}
                </div>
              </div>
            )
          })}
        </div>
      </div>
    </section>
  )
}
