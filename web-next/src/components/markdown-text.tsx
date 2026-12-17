"use client"

import * as React from "react"
import ReactMarkdown, { type Components } from "react-markdown"
import remarkGfm from "remark-gfm"
import remarkMath from "remark-math"
import { MermaidPreview } from "@/components/mermaid-preview"
import rehypeKatex from "rehype-katex"
import { remarkStandaloneDisplayMath } from "@/lib/markdown-math"
import { ExternalLink, GitBranch, ImageOff, Maximize2 } from "lucide-react"

import { Badge } from "@/components/ui/badge"
import { ScrollArea, ScrollBar } from "@/components/ui/scroll-area"
import { Dialog, DialogContent, DialogTitle } from "@/components/ui/dialog"
import {
  type OpenSessionFilePreview,
  useSessionFilePreviewOpener,
} from "@/components/session/session-file-preview-context"
import { cn } from "@/lib/utils"
import { SourceCodeBlock, SourceCodeContent } from "@/components/source-code-block"
import { openNativeFilePreviewWindow } from "@/lib/file-preview-window"
import { dashboardApi } from "@/features/dashboard/api"
import {
  inlineCodeFilePath,
  isExternalMarkdownHref,
  markdownUrlTransform,
  sessionFileImagePath,
  sessionFileLinkPath,
} from "@/lib/session-file-link"
import type { SessionView } from "@/features/dashboard/types"
import { useTranslations } from "next-intl"

export const MarkdownText = React.memo(function MarkdownText({
  text,
  token,
  session,
  inverted,
}: {
  text: string
  token?: string
  session?: SessionView
  inverted?: boolean
}) {
  return <MarkdownBody text={text} token={token} session={session} inverted={inverted} />
})

type MarkdownImageContextValue = {
  token?: string
  connectorId?: string
  root?: string
}

const MarkdownImageContext = React.createContext<MarkdownImageContextValue>({})
const MARKDOWN_IMAGE_CLASS =
  "my-2 block h-auto max-h-[min(60vh,420px)] max-w-full rounded-lg object-contain"

const MarkdownImage: Components["img"] = ({ src, alt, title }) => {
  const value = typeof src === "string" ? src.trim() : ""
  const { token, connectorId, root } = React.useContext(MarkdownImageContext)
  const sessionPath =
    token && connectorId ? sessionFileImagePath(value, true) : null

  if (!value) return null
  if (!sessionPath || !token || !connectorId) {
    return (
      // eslint-disable-next-line @next/next/no-img-element
      <img
        src={value}
        alt={alt ?? ""}
        title={title ?? undefined}
        loading="lazy"
        decoding="async"
        className={MARKDOWN_IMAGE_CLASS}
      />
    )
  }

  return (
    <SessionFileMarkdownImage
      token={token}
      connectorId={connectorId}
      root={root || "."}
      path={sessionPath}
      alt={alt ?? ""}
      title={title ?? undefined}
    />
  )
}

function SessionFileMarkdownImage({
  token,
  connectorId,
  root,
  path,
  alt,
  title,
}: {
  token: string
  connectorId: string
  root: string
  path: string
  alt: string
  title?: string
}) {
  const fallbackName = fileNameFromPath(path)
  const [state, setState] = React.useState<
    | { status: "loading" }
    | { status: "ready"; src: string }
    | { status: "error" }
  >({ status: "loading" })

  React.useEffect(() => {
    let cancelled = false
    let objectUrl: string | null = null
    setState({ status: "loading" })

    async function load() {
      try {
        const response = await dashboardApi.connectorFsRead(
          token,
          connectorId,
          root,
          path,
        )
        const file = response.result
        const blob = await dashboardApi.downloadBlob(token, file.downloadUrl)
        if (cancelled) return
        const mediaType = markdownImageMediaType(
          file.mediaType,
          file.name || fallbackName,
          blob.type,
        )
        const typedBlob = blob.type === mediaType
          ? blob
          : new Blob([blob], { type: mediaType })
        objectUrl = URL.createObjectURL(typedBlob)
        if (cancelled) {
          URL.revokeObjectURL(objectUrl)
          objectUrl = null
          return
        }
        setState({ status: "ready", src: objectUrl })
      } catch {
        if (!cancelled) setState({ status: "error" })
      }
    }

    void load()
    return () => {
      cancelled = true
      if (objectUrl) {
        URL.revokeObjectURL(objectUrl)
        objectUrl = null
      }
    }
  }, [connectorId, fallbackName, path, root, token])

  if (state.status === "loading") {
    return (
      <span
        role="status"
        aria-label={alt || fallbackName}
        className="aa-attachment-shimmer my-2 block h-32 w-[min(320px,75vw)] rounded-lg bg-muted/40"
      />
    )
  }

  if (state.status === "error") {
    return (
      <span
        role="img"
        aria-label={alt || fallbackName}
        title={alt || undefined}
        className="my-2 inline-flex max-w-full items-center gap-2 rounded-lg border border-border/60 px-3 py-2 text-xs text-muted-foreground"
      >
        <ImageOff className="size-4 shrink-0" />
        <span className="min-w-0 truncate">{alt || fallbackName}</span>
      </span>
    )
  }

  return (
    // eslint-disable-next-line @next/next/no-img-element
    <img
      src={state.src}
      alt={alt}
      title={title}
      decoding="async"
      className={MARKDOWN_IMAGE_CLASS}
      onError={() => setState({ status: "error" })}
    />
  )
}

function markdownImageMediaType(
  mediaType: string | undefined,
  name: string,
  blobType: string,
) {
  const usable = (value: string | undefined) => {
    const type = value?.trim()
    return type && type !== "application/octet-stream" && !type.endsWith("/*")
      ? type
      : ""
  }
  const explicit = usable(mediaType) || usable(blobType)
  if (explicit) return explicit

  const lower = name.toLowerCase()
  if (/\.(png|apng)$/.test(lower)) return "image/png"
  if (/\.jpe?g$/.test(lower)) return "image/jpeg"
  if (/\.gif$/.test(lower)) return "image/gif"
  if (/\.webp$/.test(lower)) return "image/webp"
  if (/\.avif$/.test(lower)) return "image/avif"
  if (/\.svg$/.test(lower)) return "image/svg+xml"
  if (/\.bmp$/.test(lower)) return "image/bmp"
  return mediaType || blobType || "application/octet-stream"
}

// Keep the component identity stable while streamed message text changes.
const MarkdownPre: Components["pre"] = ({ node, children, ...props }) => {
  const block = node?.children[0]
  if (block?.type !== "element" || block.tagName !== "code") {
    return <pre {...props}>{children}</pre>
  }
  const classes = block.properties.className
  const language = (Array.isArray(classes) ? classes.map(String) : String(classes ?? "").split(/\s+/))
    .find((name) => name.startsWith("language-"))?.slice(9) || "text"
  const code = block.children.map((child) => child.type === "text" ? child.value : "").join("").replace(/\n$/, "")
  return <MarkdownCodeBlock code={code} language={language} />
}

// Module-level so streamed text updates don't remount the table and drop its expanded state.
const MarkdownTable: Components["table"] = ({ node: _node, children, ...props }) => (
  <MarkdownTableBlock {...props}>{children}</MarkdownTableBlock>
)

function MarkdownTableBlock({ children, ...props }: React.ComponentProps<"table">) {
  const tSession = useTranslations("dashboard.session")
  const [fullscreen, setFullscreen] = React.useState(false)
  const label = tSession("tableFullscreen")

  return (
    <div className="relative my-3 min-w-0 max-w-full">
      <ScrollArea contentWide className="min-w-0 max-w-full rounded-xl border border-border">
        <table className="w-full min-w-max border-collapse text-sm" {...props}>
          {children}
        </table>
        <ScrollBar orientation="horizontal" />
      </ScrollArea>
      <button
        type="button"
        onClick={() => setFullscreen(true)}
        aria-label={label}
        title={label}
        className="absolute top-1.5 right-1.5 z-10 rounded-md border border-border/60 bg-background/90 p-1 text-muted-foreground opacity-70 shadow-sm transition hover:bg-accent hover:text-foreground hover:opacity-100 focus-visible:opacity-100 supports-backdrop-filter:backdrop-blur-sm"
      >
        <Maximize2 className="size-3.5" />
      </button>
      <Dialog open={fullscreen} onOpenChange={setFullscreen}>
        <DialogContent
          aria-describedby={undefined}
          className="top-0 left-0 flex h-dvh w-screen max-w-none translate-x-0 translate-y-0 flex-col gap-0 overflow-hidden rounded-none p-0 sm:max-w-none"
        >
          <DialogTitle className="flex h-12 shrink-0 items-center border-b border-border px-4 text-sm font-medium">
            {label}
          </DialogTitle>
          <div className="min-h-0 flex-1 overflow-auto p-4">
            <div className="w-max min-w-full overflow-hidden rounded-xl border border-border">
              <table className="w-full min-w-max border-collapse text-sm">
                {children}
              </table>
            </div>
          </div>
        </DialogContent>
      </Dialog>
    </div>
  )
}

function MarkdownBody({
  text,
  token,
  session,
  inverted,
}: {
  text: string
  token?: string
  session?: SessionView
  inverted?: boolean
}) {
  const openFilePreview = useSessionFilePreviewOpener()
  const imageContext = React.useMemo<MarkdownImageContextValue>(
    () => ({
      token,
      connectorId: session?.connectorId,
      root: session?.cwd || ".",
    }),
    [session?.connectorId, session?.cwd, token],
  )

  return (
    <MarkdownImageContext.Provider value={imageContext}>
      <div
        className={cn(
          "markdown-body min-w-0 space-y-3 text-sm leading-relaxed [&_a]:underline [&_blockquote]:border-l [&_blockquote]:pl-3 [&_code]:text-[1em] [&_li]:ml-5 [&_ol]:list-decimal [&_pre]:m-0 [&_ul]:list-disc",
          inverted
            ? "[&_pre]:border-primary-foreground/15"
            : "[&_pre]:border-border",
        )}
      >
        <ReactMarkdown
          remarkPlugins={[remarkGfm, remarkMath, remarkStandaloneDisplayMath, remarkGitDirectiveBadges]}
          rehypePlugins={[rehypeKatex]}
          urlTransform={markdownUrlTransform}
          components={{
            img: MarkdownImage,
          pre: MarkdownPre,
          code({ className, children, node: _node, ...props }) {
            const previewPath = typeof children === "string" ? inlineCodeFilePath(children) : null
            if (previewPath && token && session) {
              return (
                <span
                  role="button"
                  tabIndex={0}
                  className="inline-flex max-w-full items-baseline gap-0.5 rounded-none bg-transparent p-0 align-baseline text-[1em] text-inherit underline underline-offset-2 hover:text-foreground"
                  onClick={() => openSessionFilePreview(token, session, previewPath, openFilePreview)}
                  onKeyDown={(event) => {
                    if (event.key === "Enter" || event.key === " ") {
                      openSessionFilePreview(token, session, previewPath, openFilePreview)
                    }
                  }}
                >
                  <span className="min-w-0 truncate">{children}</span>
                  <ExternalLink className="relative -top-0.5 size-3 shrink-0" />
                </span>
              )
            }
            return (
              <code
                className={cn(
                  className,
                  "rounded-md bg-secondary px-1.5 py-0.5 text-secondary-foreground",
                )}
                {...props}
              >
                {children}
              </code>
            )
          },
          a({ href, children, node: _node, ...props }) {
            // Pure in-page anchors must scroll within the current page without
            // touching location.hash, which would drive this hash-routed SPA to
            // the login screen (e.g. `#section-1` is not an app route).
            if (href?.startsWith("#")) {
              return (
                <a
                  href={href}
                  {...props}
                  onClick={(event) => {
                    event.preventDefault()
                    const id = href.slice(1)
                    document.getElementById(id)?.scrollIntoView({ block: "start" })
                  }}
                >
                  {children}
                </a>
              )
            }
            if (!href || isExternalMarkdownHref(href) || !token || !session) {
              return (
                <a href={href} target="_blank" rel="noreferrer" {...props}>
                  {children}
                </a>
              )
            }
            const path = sessionFileLinkPath(href) ?? href
            return (
              <span
                role="button"
                tabIndex={0}
                className="inline-flex max-w-full items-baseline gap-0.5 align-baseline text-left underline underline-offset-2 hover:text-foreground"
                onClick={() => openSessionFilePreview(token, session, path, openFilePreview)}
                onKeyDown={(event) => {
                  if (event.key === "Enter" || event.key === " ") {
                    openSessionFilePreview(token, session, path, openFilePreview)
                  }
                }}
              >
                <span className="min-w-0 truncate">{children}</span>
                <ExternalLink className="relative -top-0.5 size-3 shrink-0" />
              </span>
            )
          },
          table: MarkdownTable,
          thead({ children, ...props }) {
            return (
              <thead className="border-b border-border bg-muted/40" {...props}>
                {children}
              </thead>
            )
          },
          tbody({ children, ...props }) {
            return <tbody className="divide-y divide-border" {...props}>{children}</tbody>
          },
          tr({ children, ...props }) {
            return (
              <tr className="transition-colors hover:bg-muted/25" {...props}>
                {children}
              </tr>
            )
          },
          th({ children, ...props }) {
            return (
              <th className="border-r border-border px-3 py-2 text-left font-medium text-foreground last:border-r-0" {...props}>
                {children}
              </th>
            )
          },
          td({ children, ...props }) {
            return (
              <td className="border-r border-border px-3 py-2 align-top text-foreground/90 last:border-r-0" {...props}>
                {children}
              </td>
            )
          },
          span({ children, ...props }) {
            const directiveProps = props as React.HTMLAttributes<HTMLSpanElement> & {
              "data-git-actions"?: string
              "data-git-directive"?: string
            }
            if (directiveProps["data-git-directive"] === "true") {
              return <GitDirectiveBadge actions={directiveProps["data-git-actions"]} />
            }
            return <span {...props}>{children}</span>
          },
          }}
        >
          {text}
        </ReactMarkdown>
      </div>
    </MarkdownImageContext.Provider>
  )
}

const GIT_DIRECTIVE_ACTIONS = [
  "stage",
  "commit",
  "create-branch",
  "push",
  "create-pr",
] as const

type GitDirectiveAction = (typeof GIT_DIRECTIVE_ACTIONS)[number]

type GitDirective = {
  action: GitDirectiveAction
  attrs: Record<string, string>
}

const gitDirectivePattern = new RegExp(
  `::git-(${GIT_DIRECTIVE_ACTIONS.join("|")})\\{([^}]*)\\}`,
  "g",
)

type MarkdownAstNode = {
  type: string
  value?: string
  children?: MarkdownAstNode[]
  data?: {
    hName?: string
    hProperties?: Record<string, string>
  }
}

function remarkGitDirectiveBadges() {
  return (tree: MarkdownAstNode) => {
    replaceGitDirectivesInTextChildren(tree)
    mergeAdjacentGitDirectiveNodes(tree)
  }
}

function replaceGitDirectivesInTextChildren(node: MarkdownAstNode) {
  if (!node.children) return

  const nextChildren: MarkdownAstNode[] = []
  for (const child of node.children) {
    if (child.type === "text" && typeof child.value === "string") {
      nextChildren.push(...splitGitDirectiveTextNode(child.value))
      continue
    }
    replaceGitDirectivesInTextChildren(child)
    nextChildren.push(child)
  }
  node.children = nextChildren
}

function splitGitDirectiveTextNode(text: string): MarkdownAstNode[] {
  const matches = Array.from(text.matchAll(gitDirectivePattern))
  if (matches.length === 0) return [{ type: "text", value: text }]

  const nodes: MarkdownAstNode[] = []
  let cursor = 0
  let pendingDirectives: GitDirective[] = []

  const flushDirectives = () => {
    if (pendingDirectives.length === 0) return
    nodes.push(gitDirectiveNode(pendingDirectives))
    pendingDirectives = []
  }

  for (const match of matches) {
    const start = match.index ?? 0
    const before = text.slice(cursor, start)
    if (before) {
      if (before.trim()) flushDirectives()
      nodes.push({ type: "text", value: before })
    }
    const action = gitDirectiveAction(match[1])
    if (!action) continue
    const directive: GitDirective = {
      action,
      attrs: parseDirectiveAttributes(match[2] ?? ""),
    }
    pendingDirectives.push(directive)
    cursor = start + match[0].length
  }

  const after = text.slice(cursor)
  if (after) {
    if (after.trim()) flushDirectives()
    nodes.push({ type: "text", value: after })
  }
  flushDirectives()
  return nodes
}

function gitDirectiveNode(directives: GitDirective[]): MarkdownAstNode {
  return {
    type: "gitDirective",
    data: {
      hName: "span",
      hProperties: {
        "data-git-directive": "true",
        "data-git-actions": serializeGitDirectives(directives),
      },
    },
  }
}

function mergeAdjacentGitDirectiveNodes(node: MarkdownAstNode) {
  if (!node.children) return

  for (const child of node.children) mergeAdjacentGitDirectiveNodes(child)
  node.children = mergeInlineGitDirectiveNodes(node.children)
  node.children = mergeGitDirectiveOnlyParagraphs(node.children)
}

function mergeInlineGitDirectiveNodes(children: MarkdownAstNode[]): MarkdownAstNode[] {
  const merged: MarkdownAstNode[] = []
  let pendingDirectives: GitDirective[] = []
  let pendingSeparators: MarkdownAstNode[] = []

  const flushDirectives = () => {
    if (pendingDirectives.length === 0) return
    merged.push(gitDirectiveNode(pendingDirectives))
    pendingDirectives = []
    pendingSeparators = []
  }

  const flushSeparators = () => {
    if (pendingSeparators.length === 0) return
    merged.push(...pendingSeparators)
    pendingSeparators = []
  }

  for (const child of children) {
    const directives = gitDirectivesFromNode(child)
    if (directives) {
      pendingDirectives.push(...directives)
      pendingSeparators = []
      continue
    }

    if (pendingDirectives.length > 0 && isGitDirectiveSeparator(child)) {
      pendingSeparators.push(child)
      continue
    }

    flushDirectives()
    flushSeparators()
    merged.push(child)
  }

  flushDirectives()
  flushSeparators()
  return merged
}

function mergeGitDirectiveOnlyParagraphs(children: MarkdownAstNode[]): MarkdownAstNode[] {
  const merged: MarkdownAstNode[] = []
  let pendingDirectives: GitDirective[] = []

  const flushDirectives = () => {
    if (pendingDirectives.length === 0) return
    merged.push({
      type: "paragraph",
      children: [gitDirectiveNode(pendingDirectives)],
    })
    pendingDirectives = []
  }

  for (const child of children) {
    const directives = gitDirectivesFromDirectiveOnlyParagraph(child)
    if (directives) {
      pendingDirectives.push(...directives)
      continue
    }

    flushDirectives()
    merged.push(child)
  }

  flushDirectives()
  return merged
}

function gitDirectivesFromDirectiveOnlyParagraph(
  node: MarkdownAstNode,
): GitDirective[] | null {
  if (node.type !== "paragraph" || !node.children) return null

  const directives: GitDirective[] = []
  for (const child of node.children) {
    const childDirectives = gitDirectivesFromNode(child)
    if (childDirectives) {
      directives.push(...childDirectives)
      continue
    }
    if (isGitDirectiveSeparator(child)) continue
    return null
  }

  return directives.length > 0 ? directives : null
}

function gitDirectivesFromNode(node: MarkdownAstNode): GitDirective[] | null {
  const actions = node.data?.hProperties?.["data-git-actions"]
  if (node.type !== "gitDirective" || typeof actions !== "string") return null

  const directives = parseGitDirectives(actions)
  return directives.length > 0 ? directives : null
}

function isGitDirectiveSeparator(node: MarkdownAstNode): boolean {
  if (node.type === "break" || node.type === "html" && node.value === "\n") return true
  if (node.type !== "text") return false
  return !node.value || node.value.trim().length === 0
}

function serializeGitDirectives(directives: GitDirective[]): string {
  return JSON.stringify(directives)
}

function parseGitDirectives(input?: string): GitDirective[] {
  if (!input) return []
  try {
    const values: unknown = JSON.parse(input)
    if (!Array.isArray(values)) return []
    return values.flatMap((value): GitDirective[] => {
      if (!isRecord(value)) return []
      const action = gitDirectiveAction(value.action)
      if (!action || !isRecord(value.attrs)) return []
      const attrs = Object.fromEntries(
        Object.entries(value.attrs).filter(
          (entry): entry is [string, string] => typeof entry[1] === "string",
        ),
      )
      return [{ action, attrs }]
    })
  } catch {
    return []
  }
}

function gitDirectiveAction(action: unknown): GitDirectiveAction | null {
  if (typeof action !== "string") return null
  return GIT_DIRECTIVE_ACTIONS.find((candidate) => candidate === action) ?? null
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value)
}

function parseDirectiveAttributes(input: string): Record<string, string> {
  const attrs: Record<string, string> = {}
  for (const match of input.matchAll(/([A-Za-z_][A-Za-z0-9_]*)="([^"]*)"/g)) {
    const key = match[1]
    if (key) attrs[key] = match[2] ?? ""
  }
  return attrs
}

function GitDirectiveBadge({ actions }: { actions?: string }) {
  const tSession = useTranslations("dashboard.session")
  const directives = parseGitDirectives(actions)
  if (directives.length === 0) return null
  return (
    <Badge variant="secondary" className="mx-0.5 inline-flex h-6 gap-1.5 rounded-full px-2.5 align-baseline font-normal">
      <GitBranch data-icon="inline-start" />
      <span className="inline-flex items-center gap-1">
        {directives.map((directive, index) => (
          <React.Fragment key={`${directive.action}-${index}`}>
            {index > 0 ? <span aria-hidden="true">·</span> : null}
            <GitDirectiveLabel directive={directive} tSession={tSession} />
          </React.Fragment>
        ))}
      </span>
    </Badge>
  )
}

function GitDirectiveLabel({
  directive,
  tSession,
}: {
  directive: GitDirective
  tSession: (key: string, values?: Record<string, string | number>) => string
}) {
  const label = gitDirectiveLabel(directive, tSession)
  const url = directive.action === "create-pr" ? safeExternalUrl(directive.attrs.url) : null
  if (!url) return label
  return (
    <a href={url} target="_blank" rel="noreferrer" className="underline underline-offset-2">
      {label}
    </a>
  )
}

function gitDirectiveLabel(
  directive: GitDirective,
  tSession: (key: string, values?: Record<string, string | number>) => string,
): string {
  if (directive.action === "stage") return tSession("gitOperationStaged")
  if (directive.action === "commit") return tSession("gitOperationCommitted")
  const branch = directive.attrs.branch
  if (directive.action === "create-branch") {
    return branch
      ? tSession("gitOperationCreatedBranchNamed", { branch })
      : tSession("gitOperationCreatedBranch")
  }
  if (directive.action === "push") {
    return branch
      ? tSession("gitOperationPushedBranch", { branch })
      : tSession("gitOperationPushed")
  }
  const isDraft = directive.attrs.isDraft === "true"
  if (isDraft) {
    return branch
      ? tSession("gitOperationCreatedDraftPrForBranch", { branch })
      : tSession("gitOperationCreatedDraftPr")
  }
  return branch
    ? tSession("gitOperationCreatedPrForBranch", { branch })
    : tSession("gitOperationCreatedPr")
}

function safeExternalUrl(value?: string): string | null {
  if (!value) return null
  try {
    const url = new URL(value)
    return url.protocol === "http:" || url.protocol === "https:" ? url.href : null
  } catch {
    return null
  }
}

function MarkdownCodeBlock({ code, language }: { code: string; language: string }) {
  const source = <SourceCodeContent code={code} language={language} />
  return (
    <SourceCodeBlock code={code} language={language}>
      {language.toLowerCase() === "mermaid" ? <MermaidPreview code={code}>{source}</MermaidPreview> : source}
    </SourceCodeBlock>
  )
}

export function openSessionFilePreview(
  token: string,
  session: SessionView,
  path: string,
  openFilePreview?: OpenSessionFilePreview | null,
) {
  const file = { name: fileNameFromPath(path), path }
  if (openFilePreview) {
    openFilePreview({
      ...file,
      source: "workspace",
      root: session.cwd || ".",
    })
    return
  }
  openNativeFilePreviewWindow({
    token,
    connectorId: session.connectorId,
    root: session.cwd || ".",
    file,
  })
}

function fileNameFromPath(path: string) {
  const normalized = path.replace(/\\/g, "/").replace(/\/+$/, "")
  return normalized.split("/").pop() || path
}
