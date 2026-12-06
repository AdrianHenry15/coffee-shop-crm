"use client"

import type { CatalogField } from "@/app/lib/catalog/types"
import {
  parseCatalogSections,
  type CatalogSection,
} from "@/app/lib/catalog/sections"

export type DraftContentSection = {
  id: string
  title: string
  kind: CatalogSection["kind"]
  body: string
  fieldKeys: string[]
}

export function editableDraftSections(
  sections: CatalogSection[],
): DraftContentSection[] {
  return sections.map((section) => ({
    id: section.id,
    title: section.title,
    kind: section.kind,
    body:
      section.kind === "text"
        ? section.content.text
        : section.kind === "list"
          ? section.content.items.join("\n")
          : "",
    fieldKeys:
      section.kind === "specifications" ? [...section.content.field_keys] : [],
  }))
}

export function serializeDraftSections(
  sections: DraftContentSection[],
): string {
  const validated = parseCatalogSections(
    sections.map((section) => ({
      id: section.id,
      title: section.title,
      kind: section.kind,
      content:
        section.kind === "text"
          ? { text: section.body.trim() }
          : section.kind === "list"
            ? {
                items: section.body
                  .split(/\r?\n/)
                  .map((line) => line.trim())
                  .filter(Boolean),
              }
            : { field_keys: section.fieldKeys },
    })),
  )

  return JSON.stringify(validated)
}

type Props = {
  sections: DraftContentSection[]
  fields: CatalogField[]
  disabled: boolean
  onChange: (sections: DraftContentSection[]) => void
}

const inputClass =
  "w-full rounded-lg border border-border bg-background px-3 py-2 text-sm text-foreground"

const buttonClass =
  "rounded-lg border border-border px-3 py-2 text-sm font-medium text-foreground hover:bg-surface-secondary disabled:opacity-50"

export function CatalogWorkingDraftContent({
  sections,
  fields,
  disabled,
  onChange,
}: Props) {
  function update(
    id: string,
    changes: Partial<Omit<DraftContentSection, "id">>,
  ) {
    onChange(
      sections.map((section) =>
        section.id === id ? { ...section, ...changes } : section,
      ),
    )
  }

  function add(kind: CatalogSection["kind"]) {
    if (disabled || sections.length >= 30) return

    onChange([
      ...sections,
      {
        id: crypto.randomUUID(),
        title:
          kind === "text"
            ? "Description"
            : kind === "list"
              ? "Features"
              : "Specifications",
        kind,
        body: "",
        fieldKeys: [],
      },
    ])
  }

  function move(index: number, direction: -1 | 1) {
    const next = [...sections]
    const destination = index + direction
    const current = next[index]
    const other = next[destination]

    if (disabled || !current || !other) return

    next[index] = other
    next[destination] = current
    onChange(next)
  }

  return (
    <section className="space-y-5 rounded-xl border border-border bg-surface p-6">
      <header className="space-y-2">
        <h2 className="font-mono text-lg font-semibold text-foreground">
          Page content
        </h2>
        <p className="text-sm text-muted">
          Edit descriptions, feature lists, and specification groups.
        </p>
      </header>

      <fieldset disabled={disabled} className="space-y-5">
        <legend className="sr-only">Product page content</legend>

        <div className="flex flex-wrap gap-2">
          <button
            type="button"
            disabled={sections.length >= 30}
            onClick={() => add("text")}
            className={buttonClass}>
            Add description
          </button>
          <button
            type="button"
            disabled={sections.length >= 30}
            onClick={() => add("list")}
            className={buttonClass}>
            Add feature list
          </button>
          <button
            type="button"
            disabled={sections.length >= 30 || fields.length === 0}
            onClick={() => add("specifications")}
            className={buttonClass}>
            Add specifications
          </button>
        </div>

        {sections.length === 0 && (
          <p className="rounded-lg border border-dashed border-border p-5 text-sm text-muted">
            No page content yet.
          </p>
        )}

        {sections.map((section, index) => (
          <section
            key={section.id}
            className="space-y-4 rounded-lg border border-border p-4">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <h3 className="font-mono text-sm font-semibold text-foreground">
                {section.title || `Section ${index + 1}`}
              </h3>

              <div className="flex flex-wrap gap-2">
                <button
                  type="button"
                  disabled={index === 0}
                  onClick={() => move(index, -1)}
                  className={buttonClass}>
                  Move up
                </button>
                <button
                  type="button"
                  disabled={index === sections.length - 1}
                  onClick={() => move(index, 1)}
                  className={buttonClass}>
                  Move down
                </button>
                <button
                  type="button"
                  onClick={() =>
                    onChange(
                      sections.filter((entry) => entry.id !== section.id),
                    )
                  }
                  className={buttonClass}>
                  Remove
                </button>
              </div>
            </div>

            <label className="block space-y-2">
              <span className="text-sm font-medium text-foreground">
                Section title
              </span>
              <input
                value={section.title}
                onChange={(event) =>
                  update(section.id, { title: event.target.value })
                }
                required
                maxLength={100}
                className={inputClass}
              />
            </label>

            {section.kind === "specifications" ? (
              <fieldset className="space-y-3">
                <legend className="mb-2 text-sm font-medium text-foreground">
                  Specification fields
                </legend>

                {fields.map((field) => (
                  <label
                    key={field.key}
                    className="flex items-center gap-2 text-sm text-foreground">
                    <input
                      type="checkbox"
                      checked={section.fieldKeys.includes(field.key)}
                      onChange={(event) =>
                        update(section.id, {
                          fieldKeys: event.target.checked
                            ? [...section.fieldKeys, field.key]
                            : section.fieldKeys.filter(
                                (key) => key !== field.key,
                              ),
                        })
                      }
                      className="size-4 accent-primary"
                    />
                    {field.label}
                    {field.unit ? ` (${field.unit})` : ""}
                  </label>
                ))}
              </fieldset>
            ) : (
              <label className="block space-y-2">
                <span className="text-sm font-medium text-foreground">
                  {section.kind === "text"
                    ? "Description"
                    : "Features — one per line"}
                </span>
                <textarea
                  value={section.body}
                  onChange={(event) =>
                    update(section.id, { body: event.target.value })
                  }
                  required
                  rows={section.kind === "text" ? 8 : 6}
                  maxLength={section.kind === "text" ? 20000 : 100100}
                  className={inputClass}
                />
              </label>
            )}
          </section>
        ))}
      </fieldset>
    </section>
  )
}
