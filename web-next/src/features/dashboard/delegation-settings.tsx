"use client"

import { useEffect, useId, useState } from "react"
import { useTranslations } from "next-intl"
import { toast } from "sonner"

import { Button } from "@/components/ui/button"
import { Field, FieldGroup, FieldLabel } from "@/components/ui/field"
import { Input } from "@/components/ui/input"
import { Switch } from "@/components/ui/switch"
import { apiClient } from "@/lib/api"

type Worker = { runtimeId: string; name: string; projects: string[]; capabilities: string[] }
type Settings = { slots: number; workers: Worker[] }
type Response = { settings: Settings; reporting: boolean }
type Draft = { slots: string; workers: Record<string, { name: string; projects: string; capabilities: string }> }
type Runtime = { id: string; name: string }

const tags = (value: string) => Array.from(new Set(value.split(/[\s,，]+/).filter(Boolean)))
const validTags = (values: string[]) => values.length <= 64 && values.every((value) => /^[a-zA-Z0-9._:-]{1,128}$/.test(value))

export function DelegationSettingsSection({
  connectorId, token, online, runtimes,
}: {
  connectorId: string; token: string; online: boolean; runtimes: Runtime[]
}) {
  const t = useTranslations("dashboard.device.delegation")
  const id = useId()
  const path = `/connectors/${encodeURIComponent(connectorId)}/delegation-settings`
  const [draft, setDraft] = useState<Draft | null>(null)
  const [reporting, setReporting] = useState(false)
  const [loadFailed, setLoadFailed] = useState(false)
  const [attempt, setAttempt] = useState(0)
  const [saving, setSaving] = useState(false)
  const [dirty, setDirty] = useState(false)

  useEffect(() => {
    let active = true
    void apiClient.get<Response>(path, { token }).then(({ settings, reporting }) => {
      if (!active) return
      setDraft({
        slots: String(settings.slots),
        workers: Object.fromEntries(settings.workers.map((worker) => [worker.runtimeId, {
          name: worker.name, projects: worker.projects.join(", "), capabilities: worker.capabilities.join(", "),
        }])),
      })
      setReporting(reporting)
      setLoadFailed(false)
    }).catch(() => { if (active) setLoadFailed(true) })
    return () => { active = false }
  }, [attempt, path, token])

  useEffect(() => {
    if (!online || !draft) return
    let active = true
    const refresh = () => {
      void apiClient.get<Response>(path, { token })
        .then((result) => { if (active) setReporting(result.reporting) })
        .catch(() => { if (active) setReporting(false) })
    }
    refresh()
    const timer = setInterval(refresh, 20_000)
    return () => { active = false; clearInterval(timer) }
  }, [Boolean(draft), online, path, token])

  const entries = Object.entries(draft?.workers ?? {})
  const eligible = new Set(runtimes.map((runtime) => runtime.id))
  const options = [...runtimes, ...entries.filter(([key]) => !eligible.has(key)).map(([key, worker]) => ({
    id: key, name: t("missing", { name: worker.name }),
  }))]
  const slots = Number(draft?.slots)
  const workers = entries.map(([runtimeId, worker]) => ({
    runtimeId, name: worker.name.trim(), projects: tags(worker.projects), capabilities: tags(worker.capabilities),
  }))
  const valid = Number.isInteger(slots) && slots >= 1 && slots <= 64 && workers.length <= 64
    && workers.every((worker) => eligible.has(worker.runtimeId) && worker.name.length > 0
      && worker.name.length <= 128 && worker.projects.length > 0
      && validTags(worker.projects) && validTags(worker.capabilities))

  function change(next: Draft) {
    setDraft(next)
    setDirty(true)
  }

  async function save() {
    if (!valid || !dirty || saving) return
    setSaving(true)
    try {
      const result = await apiClient.put<Response>(path, { slots, workers }, { token })
      setReporting(result.reporting)
      setDirty(false)
      toast.success(t("saved"))
    } catch {
      toast.error(t("saveFailed"))
    } finally {
      setSaving(false)
    }
  }

  return (
    <section className="mb-8 space-y-3" aria-labelledby={`${id}-heading`}>
      <h2 id={`${id}-heading`} className="text-xs font-semibold uppercase text-muted-foreground">{t("title")}</h2>
      {!draft ? (
        <p className="text-sm text-muted-foreground" role="status">
          {loadFailed ? t("loadFailed") : t("loading")}
          {loadFailed && <Button variant="link" size="sm" onClick={() => { setLoadFailed(false); setAttempt(attempt + 1) }}>{t("retry")}</Button>}
        </p>
      ) : (
        <form onSubmit={(event) => { event.preventDefault(); void save() }}>
          <fieldset disabled={saving} className="space-y-4">
            <p className="text-xs text-muted-foreground" role="status">
              {online ? (reporting ? t("reporting") : t("waiting")) : t("offline")}
            </p>
            {options.length === 0 && <p className="text-sm text-muted-foreground">{t("noAgents")}</p>}
            {options.map((runtime, index) => {
              const worker = Object.hasOwn(draft.workers, runtime.id) ? draft.workers[runtime.id] : undefined
              const fieldId = `${id}-${index}`
              return (
                <div key={runtime.id} className="space-y-3 border-t py-3">
                  <div className="flex items-center justify-between gap-3">
                    <FieldLabel htmlFor={fieldId} className="min-w-0 break-words">{runtime.name}</FieldLabel>
                    <Switch id={fieldId} checked={Boolean(worker)} disabled={saving} onCheckedChange={(checked) => {
                      const next = { ...draft.workers }
                      if (checked) change({ ...draft, workers: { ...next, [runtime.id]: { name: runtime.name, projects: "", capabilities: "" } } })
                      else {
                        delete next[runtime.id]
                        change({ ...draft, workers: next })
                      }
                    }} />
                  </div>
                  {worker && eligible.has(runtime.id) && (
                    <FieldGroup className="grid gap-3 sm:grid-cols-3">
                      {(["name", "projects", "capabilities"] as const).map((field) => (
                        <Field key={field} className="min-w-0 gap-1.5">
                          <FieldLabel htmlFor={`${fieldId}-${field}`}>{t(field)}</FieldLabel>
                          <Input id={`${fieldId}-${field}`} value={worker[field]}
                            required={field !== "capabilities"} maxLength={field === "name" ? 128 : 8256}
                            placeholder={field === "projects" ? "ios-app, web-app" : field === "capabilities" ? "swift, review" : undefined}
                            onChange={(event) => change({ ...draft, workers: { ...draft.workers, [runtime.id]: { ...worker, [field]: event.target.value } } })} />
                        </Field>
                      ))}
                    </FieldGroup>
                  )}
                </div>
              )
            })}
            {(options.length > 0 || dirty) && (
              <div className="flex flex-wrap items-end gap-3">
                <Field className="w-auto gap-1.5">
                  <FieldLabel htmlFor={`${id}-slots`}>{t("slots")}</FieldLabel>
                  <Input id={`${id}-slots`} className="max-w-24" type="number" min={1} max={64} required value={draft.slots}
                    onChange={(event) => change({ ...draft, slots: event.target.value })} />
                </Field>
                <Button type="submit" size="sm" disabled={!dirty || !valid || saving}>{saving ? t("saving") : t("save")}</Button>
              </div>
            )}
            {dirty && !valid && <p className="text-xs text-muted-foreground" role="status">{t("invalid")}</p>}
          </fieldset>
        </form>
      )}
    </section>
  )
}
