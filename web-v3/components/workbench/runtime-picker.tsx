"use client"

import { useMemo, useState } from "react"
import { CheckIcon, ChevronDownIcon, LoaderCircleIcon, SearchIcon, SlidersHorizontalIcon } from "lucide-react"

import { useI18n } from "@/components/i18n-provider"
import { AgentIcon } from "@/components/workbench/agent-icon"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover"
import type { SelectionValue } from "@/lib/aap/web-client"
import type { ConfigOption } from "@/lib/types/v3"
import { cleanModelDisplayName } from "@/lib/providers/vendor-models"
import { cn } from "@/lib/utils"
import { EffortSlider, isModelOption, isThoughtOption } from "@/components/conversation/config-pickers"

interface RuntimePickerProps {
  agent: string | null
  agentName: string
  runtimes: readonly { id: string; name: string }[]
  config: ConfigOption[]
  loading: boolean
  disabled?: boolean
  onAgentChange: (agent: string) => void
  onConfig: (id: string, value: SelectionValue) => void
  compact?: boolean
}

function choiceLabel(choice: ConfigOption["options"][number]): string {
  const raw = choice.short_label?.trim() || choice.name?.trim() || choice.value
  const cleaned = cleanModelDisplayName(raw).replace(/\s*\((recommended|latest)\)\s*$/i, "").trim()
  if (!cleaned || cleaned.toLowerCase() === "default") {
    return cleanModelDisplayName(choice.value) || choice.value
  }
  return cleaned
}

function modelChoiceLabel(choice: ConfigOption["options"][number]): string {
  const name = choice.short_label?.trim() || choice.name?.trim()
  const looksLikeDescription =
    !name ||
    name.length > 42 ||
    /frontier model|complex coding|real-world|research|description/i.test(name)
  return cleanModelDisplayName(looksLikeDescription ? choice.value : name).replace(
    /\s*\((recommended|latest)\)\s*$/i,
    ""
  )
}

export function RuntimePicker({
  agent,
  agentName,
  runtimes,
  config,
  loading,
  disabled = false,
  onAgentChange,
  onConfig,
  compact = false,
}: RuntimePickerProps) {
  const { t } = useI18n()
  const [open, setOpen] = useState(false)
  const [query, setQuery] = useState("")
  const model = config.find(isModelOption)
  const thought = config.find(isThoughtOption)
  const currentModel = model?.options.find((option) => option.value === model.current)
  const currentThought = thought?.options.find((option) => option.value === thought.current)
  const currentModelLabel =
    currentModel
      ? modelChoiceLabel(currentModel)
      : model?.current && model.current !== "default"
        ? cleanModelDisplayName(model.current)
        : null
  const summary = [currentModelLabel, currentThought ? choiceLabel(currentThought) : null]
    .filter(Boolean)
    .join(" · ")

  const filteredRuntimes = useMemo(() => {
    const normalized = query.trim().toLocaleLowerCase()
    if (!normalized) return runtimes
    return runtimes.filter((runtime) =>
      `${runtime.name} ${runtime.id}`.toLocaleLowerCase().includes(normalized)
    )
  }, [query, runtimes])

  const modelOptions = useMemo(() => {
    if (!model || !model.current || model.current === "default" || model.options.some((option) => option.value === model.current)) {
      return model?.options ?? []
    }
    return [
      {
        value: model.current,
        name: cleanModelDisplayName(model.current),
        short_label: cleanModelDisplayName(model.current),
      },
      ...model.options,
    ]
  }, [model])

  const filteredModels = useMemo(() => {
    const normalized = query.trim().toLocaleLowerCase()
    if (!model || !normalized) return modelOptions
    return modelOptions.filter((option) =>
      `${option.name} ${option.value}`.toLocaleLowerCase().includes(normalized)
    )
  }, [model, modelOptions, query])

  return (
    <Popover
      open={open}
      onOpenChange={(next) => {
        setOpen(next)
        if (!next) setQuery("")
      }}
    >
      <PopoverTrigger
        render={
          <Button
            variant="outline"
            className={cn(
              "h-8 max-w-full min-w-0 gap-1 rounded-full px-2.5 text-sm font-normal text-muted-foreground",
              compact ? "size-8 justify-center p-0" : "border-0 bg-transparent"
            )}
            disabled={disabled}
            aria-label={t("newConv.runtime")}
          />
        }
      >
        {loading ? (
          <LoaderCircleIcon className="size-4 shrink-0 animate-spin text-muted-foreground" />
        ) : agent ? (
          <AgentIcon agent={agent} name={agentName} />
        ) : (
          <SlidersHorizontalIcon className="size-4 shrink-0 text-muted-foreground" />
        )}
        {!compact && agent && summary && <span className="min-w-0 truncate">{summary}</span>}
        {!compact && agent && !summary && <span className="min-w-0 truncate">{t("newConv.chooseRuntime")}</span>}
        {!compact && !agent && <span className="min-w-0 truncate">{t("newConv.chooseRuntime")}</span>}
        <ChevronDownIcon className="size-3.5 shrink-0 opacity-60" />
      </PopoverTrigger>
      <PopoverContent
        align="start"
        sideOffset={8}
        className="w-[28rem] max-w-[calc(100vw-1rem)] gap-0 overflow-hidden p-1.5"
      >
        <div className="relative -mx-1.5 -mt-1.5 border-b border-border/60 px-3 pb-2 pt-1.5">
          <SearchIcon className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" />
          <Input
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            placeholder={t("newConv.searchRuntime")}
            className="h-9 border-0 bg-surface-raised pl-9 shadow-none outline-none focus:border-0 focus:ring-0 focus-visible:border-0 focus-visible:ring-0"
            autoFocus
          />
        </div>
        <div className="grid h-[min(22rem,calc(var(--available-height,40rem)-8rem))] max-h-[min(22rem,calc(var(--available-height,40rem)-8rem))] min-h-0 grid-cols-1 overflow-hidden sm:grid-cols-[3.5rem_minmax(0,1fr)]">
          <section className="min-h-0 border-b border-border/60 px-3 pb-2 pt-3 sm:border-b-0 sm:border-r">
            <p className="sr-only">{t("newConv.agent")}</p>
            <div className="flex max-h-40 gap-1 overflow-x-auto sm:h-full sm:max-h-none sm:flex-col sm:items-center sm:overflow-y-auto">
              {filteredRuntimes.length ? (
                filteredRuntimes.map((runtime) => {
                  const selected = runtime.id === agent
                  return (
                    <button
                      key={runtime.id}
                      type="button"
                      title={runtime.name}
                      aria-label={runtime.name}
                      aria-pressed={selected}
                      className={cn(
                        "flex size-8 shrink-0 items-center justify-center rounded-lg outline-none transition-colors hover:bg-accent focus-visible:bg-accent",
                        selected && "bg-secondary font-medium text-foreground"
                      )}
                      onClick={() => onAgentChange(runtime.id)}
                    >
                      <AgentIcon agent={runtime.id} name={runtime.name} />
                    </button>
                  )
                })
              ) : (
                <p className="px-3 py-2 text-sm text-muted-foreground">{t("palette.noResults")}</p>
              )}
            </div>
          </section>

          <div className="flex h-full min-h-0 min-w-0 flex-col px-1 sm:pl-3">
            <div className="min-h-0 min-w-0 flex-1 overflow-y-auto overscroll-contain [scrollbar-gutter:stable]">
              {model && (
                <section className="py-1">
                  <p className="px-3 py-2 text-xs text-muted-foreground">{t("composer.selectModel")}</p>
                  {filteredModels.map((option) => {
                    const selected = option.value === model.current
                    return (
                      <button
                        key={option.value}
                        type="button"
                        className={cn(
                          "flex w-full items-center gap-2.5 rounded-xl px-3 py-2 text-left text-sm outline-none transition-colors hover:bg-accent focus-visible:bg-accent",
                          selected && "bg-secondary font-medium text-foreground"
                        )}
                        onClick={() => onConfig(model.id, option.value)}
                      >
                        <span className="min-w-0 flex-1 truncate">{modelChoiceLabel(option)}</span>
                        {selected && <CheckIcon className="size-4 shrink-0 text-foreground" />}
                      </button>
                    )
                  })}
                </section>
              )}

              {!model && !thought && !loading && (
                <p className="border-t border-border/60 px-3 py-3 text-sm text-muted-foreground">{t("newConv.runtimeUnavailable")}</p>
              )}
            </div>

            {thought && (
              <section className="shrink-0 border-t border-border/60 py-1">
                <EffortSlider
                  option={{
                    ...thought,
                    options: thought.options.map((option) => ({
                      ...option,
                      name: choiceLabel(option),
                    })),
                  }}
                  label={`${t("composer.reasoningStrength")} · ${currentThought ? choiceLabel(currentThought) : "—"}`}
                  onChange={onConfig}
                  hideCurrentLabel
                  hideEndLabel
                />
                {currentThought?.description && (
                  <p className="px-3 pb-2 text-xs text-muted-foreground">{currentThought.description}</p>
                )}
              </section>
            )}
          </div>
        </div>
      </PopoverContent>
    </Popover>
  )
}
