import SwiftUI

struct SessionTimelineGroupView: View, Equatable {
    let group: ChatTimelineGroup
    let chat: SessionChatModel
    let onAttachment: (V2AttachmentContent) -> Void
    let onFile: (String) -> Void
    var turnAction: TimelineTurnAction?
    /// Interaction cards targeting rows of this group. Passing the subset keeps
    /// unrelated groups equal when another row's notice changes.
    var inlineNotices: [SessionNoticeModel] = []

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.group == rhs.group && lhs.chat === rhs.chat && lhs.turnAction == rhs.turnAction
            && lhs.inlineNotices.elementsEqual(rhs.inlineNotices, by: ===)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            content
                .traceChatLayout("group-content:\(group.id)")
            if let turnAction {
                SessionTurnReviewFooter(action: turnAction, root: chat.session.metadata?.cwd,
                    hasOlderItems: chat.session.hasOlderItems, onFile: onFile)
                    .equatable()
                if !turnAction.replies.isEmpty {
                    SessionTurnActions(action: turnAction).equatable().traceChatLayout("actions:\(group.id)")
                }
            }
        }
        .traceChatLayout("group:\(group.id)", state: "footer=\(turnAction != nil)")
    }
    @ViewBuilder private var content: some View {
        if group.kind == .single { rows }
        else {
            TimelineFold(id: "group:\(group.id)", title: groupTitle,
                symbol: groupSymbol, status: group.status, disclosures: chat.disclosures,
                activity: group.activity) {
                rows
            }
        }
    }
    private var groupTitle: String { group.isProcessActivity ? group.processTitle : group.title }
    private var groupSymbol: String {
        if group.kind == .reconnect { return "wifi.slash" }
        return group.isReasoningOnly ? "sparkles" : "hammer"
    }
    private var rows: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(group.rows) { row in
                SessionTimelineRow(row: row, chat: chat, onAttachment: onAttachment, cwd: chat.session.metadata?.cwd,
                    disclosures: chat.disclosures, onFile: onFile, flattenedProcess: group.kind == .process)
                    .equatable()
                ForEach(inlineNotices.filter { $0.timelineTargetID == row.id }) { notice in
                    SessionInteractionCard(item: notice, chat: chat)
                }
            }
        }
    }
}

struct SessionTimelineEventView: View {
    let row: ChatTimelineRowModel
    let cwd: String?
    let disclosures: TimelineDisclosureState
    let onFile: (String) -> Void
    var flattenedProcess: Bool = false

    var body: some View {
        let value = row.entry(cwd: cwd)
        switch value.kind {
        case .reasoning:
            let title = row.structure.status.isActive ? String(localized: "正在思考") : String(localized: "思考过程")
            if flattenedProcess {
                if row.text.isEmpty {
                    TimelineMarkerRow(title: title, symbol: value.symbol, status: row.value.status)
                } else {
                    ChatMarkdownView(text: row.text, isStreaming: row.isRevealing, resolvesFileReferences: true)
                        .id(row.layoutGeneration).padding(.leading, 24).padding(.vertical, 4)
                        .foregroundStyle(.secondary)
                        .environment(\.chatMarkdownFont, .caption2)
                }
            } else if row.text.isEmpty {
                TimelineMarkerRow(title: title, symbol: value.symbol, status: row.value.status, activity: activity)
            } else {
                TimelineFold(id: row.id, title: title, symbol: value.symbol, status: row.value.status,
                    disclosures: disclosures, activity: activity) {
                    ChatMarkdownView(text: row.text, isStreaming: row.isRevealing, resolvesFileReferences: true)
                        .id(row.layoutGeneration).padding(.leading, 24).foregroundStyle(.secondary)
                        // Reasoning stays well below the reply text.
                        .environment(\.chatMarkdownFont, .caption2)
                }
            }
        case .compact:
            HStack(spacing: 12) {
                Rectangle().fill(.quaternary).frame(height: 1)
                Text(value.title).font(.caption).foregroundStyle(row.value.status.isFailure ? Color.red : .secondary).fixedSize()
                Rectangle().fill(.quaternary).frame(height: 1)
            }.padding(.vertical, 8)
        case .tool:
            if flattenedProcess {
                VStack(alignment: .leading, spacing: 6) {
                    TimelineMarkerRow(title: value.title, symbol: value.symbol, status: row.value.status)
                    if value.hasToolDetails {
                        TimelineToolDetails(row: row, cwd: cwd, onFile: onFile).padding(.leading, 24)
                    }
                }
            } else if value.hasToolDetails {
                TimelineFold(id: row.id, title: value.title, symbol: value.symbol, status: row.value.status,
                    disclosures: disclosures, activity: activity) {
                    TimelineToolDetails(row: row, cwd: cwd, onFile: onFile)
                }
            } else {
                TimelineMarkerRow(title: value.title, symbol: value.symbol, status: row.value.status, activity: activity)
            }
        case .artifact:
            VStack(alignment: .leading, spacing: 8) {
                if let path = value.filePath {
                    Button { onFile(path) } label: { TimelineMarkerRow(title: value.title, symbol: value.symbol, status: row.value.status, accessory: "arrow.up.right") }
                        .buttonStyle(.plain).accessibilityHint(String(localized: "打开文件预览"))
                } else if let url = value.externalURL {
                    Link(destination: url) { TimelineMarkerRow(title: value.title, symbol: value.symbol, status: row.value.status, accessory: "arrow.up.right") }
                        .buttonStyle(.plain)
                } else { TimelineMarkerRow(title: value.title, symbol: value.symbol, status: row.value.status) }
            }
        case .marker:
            if row.value.raw["content"]?["kind"]?.stringValue == "goal" {
                let goal=row.value.raw["content"]?["goal"]
                if goal?["status"]?.stringValue == "complete" {
                    if let seconds=goal?["timeUsedSeconds"]?.intValue {Text(String(localized:"目标已完成，用时 \(seconds) 秒")).font(.caption).foregroundStyle(.secondary)}
                    else {Text(String(localized:"目标已完成")).font(.caption).foregroundStyle(.secondary)}
                } else if goal?["status"]?.stringValue == "failed" {Text(String(localized:"目标未完成")).font(.caption).foregroundStyle(.secondary)}
            } else if let detail = value.detail {
                if flattenedProcess {
                    VStack(alignment: .leading, spacing: 6) {
                        TimelineMarkerRow(title: value.title, symbol: value.symbol, status: row.value.status)
                        TimelineCodePanel(label: String(localized: "Details"), code: detail.formattedJSON)
                            .clipShape(.rect(cornerRadius: 14)).padding(.leading, 24)
                    }
                } else {
                    TimelineFold(id: row.id, title: value.title, symbol: value.symbol, status: row.value.status, disclosures: disclosures) {
                        TimelineCodePanel(label: String(localized: "Details"), code: detail.formattedJSON).clipShape(.rect(cornerRadius: 14))
                    }
                }
            } else {
                TimelineMarkerRow(title: value.title, symbol: value.symbol, status: row.value.status,
                    wrapsText: row.value.raw["content"]?["code"]?.stringValue == "model_request_retry")
            }
        }
    }
    private var activity: TimelineActivity? {
        guard row.structure.isReasoning || [.tool, .fileChange].contains(row.structure.type),
              let startedAt = row.structure.activityStartedAt
        else { return nil }
        let active = row.structure.status.isActive
        return TimelineActivity(startedAt: startedAt,
            endedAt: active ? nil : row.structure.activityEndedAt,
            isActive: active)
    }
}

struct TimelineMarkerRow: View {
    let title: String
    let symbol: String
    let status: V2TimelineItemStatus
    var expanded: Bool?
    var accessory: String?
    var wrapsText: Bool = false
    var activity: TimelineActivity? = nil
    var body: some View {
        HStack(spacing: 8) {
            if let expanded { AppSymbol(expanded ? "chevron.down" : "chevron.right", size: 10).frame(width: 10) }
            if activity?.isActive == true && !status.isFailure {
                ProgressView()
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                    .tint(.secondary)
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
            } else {
                AppSymbol(symbol, size: 15).frame(width: 18)
            }
            HStack(spacing: 6) {
                Text(title).font(.system(.subheadline, design: .monospaced))
                    .lineLimit(wrapsText ? nil : 1).truncationMode(.tail)
                    .modifier(TimelineMarkerShimmer(active: status.isActive && !status.isFailure))
                if let activity {
                    TimelineElapsedLabel(activity: activity, leadingSeparator: true)
                        .layoutPriority(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let accessory { AppSymbol(accessory, size: 14) }
        }
        .foregroundStyle(status.isFailure ? Color.red : .primary)
        // Consecutive tool rows read as one list; the full-width row stays tappable.
        .frame(minHeight: 32).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(status.label)
    }
}

/// This subtree is created only inside the expanded branch of TimelineFold.
/// Collapsing destroys parsed output, patch rows, code panels and their state.
private struct TimelineToolDetails: View {
    let row: ChatTimelineRowModel
    let cwd: String?
    let onFile: (String) -> Void
    var body: some View {
        let value = row.entry(cwd: cwd)
        let changes = value.changes
        VStack(spacing: 0) {
            if let command = value.command { TimelineCodePanel(label: String(localized: "Command"), code: command) }
            if let input = value.input, input != .null && input != .object([:]) {
                TimelineCodePanel(label: String(localized: "Input"), code: input.formattedJSON)
            }
            ForEach(changes) { change in TimelineFileChangeView(change: change, onFile: onFile) }
            if let output = value.output { TimelineCodePanel(label: String(localized: "Output"), code: output) }
        }.clipShape(.rect(cornerRadius: 14))
    }
}

private struct TimelineMarkerShimmer: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        if active && !reduceMotion { content.modifier(ActiveMarkerShimmer()) }
        else { content }
    }
}

/// A local compositor animation; no per-frame timeline/model publications.
private struct ActiveMarkerShimmer: ViewModifier {
    @State private var sweeps = false
    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { geometry in
                LinearGradient(stops: [
                    .init(color: .white.opacity(0.45), location: 0),
                    .init(color: .white.opacity(0.45), location: 0.35),
                    .init(color: .white, location: 0.5),
                    .init(color: .white.opacity(0.45), location: 0.65),
                    .init(color: .white.opacity(0.45), location: 1)
                ], startPoint: .leading, endPoint: .trailing)
                .frame(width: geometry.size.width * 3)
                .offset(x: sweeps ? 0 : -geometry.size.width * 2)
            }
        }
        .onAppear {
            sweeps = false
            withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) { sweeps = true }
        }
        .onDisappear { sweeps = false }
    }
}

private struct TimelineFold<Content: View>: View {
    let id: String
    let title: String
    let symbol: String
    let status: V2TimelineItemStatus
    let disclosures: TimelineDisclosureState
    var activity: TimelineActivity? = nil
    @ViewBuilder var content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { disclosures.toggle(id) }
            } label: {
                TimelineMarkerRow(title: title, symbol: symbol, status: status,
                    expanded: disclosures.isExpanded(id), activity: activity)
            }
            .buttonStyle(.plain).accessibilityValue(disclosures.isExpanded(id) ? String(localized: "已展开") : String(localized: "已折叠"))
            if disclosures.isExpanded(id) { content().transition(.identity) }
        }
    }
}

private struct TimelineFileChangeView: View {
    let change: TimelineFileChange
    let onFile: (String) -> Void
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                AppSymbol("doc.text").foregroundStyle(.secondary)
                Text(change.action.label).font(.caption2).padding(5).background(.quaternary, in: .rect(cornerRadius: 5))
                Button { if let path = change.path { onFile(path) } } label: {
                    Text(change.displayPath).font(.system(.caption, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain).disabled(change.path == nil).accessibilityHint(String(localized: "在 Web 预览中打开文件"))
                AppSymbol("arrow.up.right", size: 12).foregroundStyle(.secondary)
            }.padding(.horizontal, 12).frame(minHeight: 44).background(.quaternary.opacity(0.4))
            if let code = change.diff ?? change.code { TimelineCodePanel(label: change.diff == nil ? "code" : "diff", code: code, isDiff: change.diff != nil) }
        }.background(Color(uiColor: .secondarySystemBackground))
    }
}

struct TimelineCodePanel: View {
    let label: String
    let code: String
    var isDiff = false
    @State private var copied = false
    @State private var memo = PanelMemo()
    @ScaledMetric(relativeTo: .caption) private var rowHeight: CGFloat = 19
    /// Diff parsing and line counting repeat only when the code changes, not
    /// when the copy feedback or a neighbouring row invalidates this body.
    private final class PanelMemo {
        var code: String?
        var displayCode = ""
        var lineCount = 0
        var diffLines: [TimelineDiff.Line] = []
    }
    private func prepared() -> PanelMemo {
        if memo.code != code {
            memo.code = code
            memo.displayCode = String(code.prefix(200_000))
            memo.lineCount = memo.displayCode.utf8.reduce(1) { $0 + ($1 == UInt8(ascii: "\n") ? 1 : 0) }
            memo.diffLines = isDiff ? TimelineDiff(memo.displayCode).lines : []
        }
        return memo
    }
    var body: some View {
        let panel = prepared()
        let displayCode = panel.displayCode
        VStack(spacing: 0) {
            HStack {
                Text(label).font(.system(.caption, design: .monospaced))
                Spacer()
                Button {
                    UIPasteboard.general.string = code; copied = true
                } label: { AppSymbol(copied ? "checkmark" : "document.on.document").frame(width: 44, height: 44) }
                .buttonStyle(.plain).accessibilityLabel(copied ? String(localized: "已复制") : String(localized: "复制 \(label)"))
                .task(id: copied) { if copied { try? await Task.sleep(for: .seconds(2)); copied = false } }
            }.padding(.leading, 12).foregroundStyle(.secondary).background(.quaternary.opacity(0.3))
            ScrollView([.horizontal, .vertical]) {
                if isDiff {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(panel.diffLines) { line in
                            HStack(alignment: .top, spacing: 8) {
                                Text(line.sign).frame(width: 10)
                                Text(line.oldLine.map(String.init) ?? "").frame(width: 34, alignment: .trailing)
                                Text(line.newLine.map(String.init) ?? "").frame(width: 34, alignment: .trailing)
                                ChatSelectableText(text: line.text.isEmpty ? " " : line.text).fixedSize(horizontal: true, vertical: false)
                                Spacer(minLength: 0)
                            }
                            .font(.system(.caption, design: .monospaced)).monospacedDigit()
                            .padding(.horizontal, 12).frame(minHeight: rowHeight)
                            .foregroundStyle(diffColor(line.kind)).background(diffColor(line.kind).opacity(line.kind == .add || line.kind == .delete ? 0.09 : 0))
                        }
                    }.padding(.vertical, 8).fixedSize(horizontal: true, vertical: false)
                } else {
                    ChatSelectableText(text: displayCode).font(.system(.caption, design: .monospaced))
                        .fixedSize(horizontal: true, vertical: false).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(height: min(320, max(76, CGFloat(panel.lineCount) * rowHeight + 24)))
            if displayCode.count < code.count { Text(String(localized: "预览已截断，复制可获取完整内容")).font(.caption).foregroundStyle(.secondary).padding(8) }
        }.background(Color(uiColor: .secondarySystemBackground))
    }
    private func diffColor(_ kind: TimelineDiff.Line.Kind) -> Color {
        switch kind { case .add: .green; case .delete: .red; case .hunk, .file, .annotation: .secondary; case .context: .primary }
    }
}
