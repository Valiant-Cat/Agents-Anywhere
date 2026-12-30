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
type Runtime = { id: string; name: string }
type SettingsResponse = { settings: { slots: number; workers: Worker[] }; reporting: boolean }
const splitTags = (value: string) => Array.from(new Set(value.split(/[\s,，]+/).filter(Boolean)))

export function DelegationSettingsSection({ connectorId, token, online, runtimes }: {
  connectorId: string
  token: string
  online: boolean
  runtimes: Runtime[]
}) {
  const t = useTranslations("dashboard.device.delegation")
  const id = useId()
  const path = `/connectors/${encodeURIComponent(connectorId)}/delegation-settings`
  const [settings, setSettings] = useState<SettingsResponse["settings"] | null>(null)
  const [reporting, setReporting] = useState(false)
  const [dirty, setDirty] = useState(false)
  const [saving, setSaving] = useState(false)

  useEffect(() => {
    void apiClient.get<SettingsResponse>(path, { token }).then((result) => {
      setSettings(result.settings)
      setReporting(result.reporting)
    }).catch(() => toast.error(t("loadFailed")))
  }, [path, t, token])

  if (!settings) {
    return <section className="mb-8"><h2 className="mb-3 text-xs font-semibold uppercase text-muted-foreground">{t("title")}</h2><p className="text-sm text-muted-foreground">{t("loading")}</p></section>
  }

  const eligible = new Set(runtimes.map((runtime) => runtime.id))
  const save = async () => {
    setSaving(true)
    try {
      const result = await apiClient.put<SettingsResponse>(path, settings, { token })
      setSettings(result.settings)
      setReporting(result.reporting)
      setDirty(false)
      toast.success(t("saved"))
    } catch {
      toast.error(t("saveFailed"))
    } finally {
      setSaving(false)
    }
  }

  return <section className="mb-8 space-y-3">
    <h2 className="text-xs font-semibold uppercase text-muted-foreground">{t("title")}</h2>
    <p className="text-xs text-muted-foreground">{online && reporting ? t("reporting") : online ? t("waiting") : t("offline")}</p>
    {runtimes.length === 0 && <p className="text-sm text-muted-foreground">{t("noAgents")}</p>}
    {runtimes.map((runtime, index) => {
      const worker = settings.workers.find((item) => item.runtimeId === runtime.id)
      const fieldId = `${id}-${index}`
      const update = (patch: Partial<Worker>) => {
        const workers = worker
          ? settings.workers.map((item) => item.runtimeId === runtime.id ? { ...item, ...patch } : item)
          : [...settings.workers, { runtimeId: runtime.id, name: runtime.name, projects: [], capabilities: [], ...patch }]
        setSettings({ ...settings, workers })
        setDirty(true)
      }
      return <div key={runtime.id} className="space-y-3 border-t py-3">
        <div className="flex items-center justify-between gap-3"><FieldLabel htmlFor={fieldId}>{runtime.name}</FieldLabel><Switch id={fieldId} checked={Boolean(worker)} onCheckedChange={(checked) => {
          setSettings({ ...settings, workers: checked ? [...settings.workers, { runtimeId: runtime.id, name: runtime.name, projects: [], capabilities: [] }] : settings.workers.filter((item) => item.runtimeId !== runtime.id) })
          setDirty(true)
        }} /></div>
        {worker && <FieldGroup className="grid gap-3 sm:grid-cols-3">
          <Field className="gap-1.5"><FieldLabel htmlFor={`${fieldId}-name`}>{t("name")}</FieldLabel><Input id={`${fieldId}-name`} value={worker.name} onChange={(event) => update({ name: event.target.value })} /></Field>
          <Field className="gap-1.5"><FieldLabel htmlFor={`${fieldId}-projects`}>{t("projects")}</FieldLabel><Input id={`${fieldId}-projects`} value={worker.projects.join(", ")} onChange={(event) => update({ projects: splitTags(event.target.value) })} /></Field>
          <Field className="gap-1.5"><FieldLabel htmlFor={`${fieldId}-capabilities`}>{t("capabilities")}</FieldLabel><Input id={`${fieldId}-capabilities`} value={worker.capabilities.join(", ")} onChange={(event) => update({ capabilities: splitTags(event.target.value) })} /></Field>
        </FieldGroup>}
      </div>
    })}
    <div className="flex items-end gap-3"><Field className="w-auto gap-1.5"><FieldLabel htmlFor={`${id}-slots`}>{t("slots")}</FieldLabel><Input id={`${id}-slots`} type="number" min={1} max={64} value={settings.slots} onChange={(event) => { setSettings({ ...settings, slots: Number(event.target.value) }); setDirty(true) }} /></Field><Button size="sm" disabled={!dirty || saving || settings.workers.some((worker) => !eligible.has(worker.runtimeId) || !worker.projects.length)} onClick={() => void save()}>{saving ? t("saving") : t("save")}</Button></div>
  </section>
}
