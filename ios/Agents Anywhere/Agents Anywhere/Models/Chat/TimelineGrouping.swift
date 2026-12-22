import Foundation
import Observation

struct TimelineActivity: Equatable {
    let startedAt: Date
    let endedAt: Date?
    let isActive: Bool

    var staticDuration: TimeInterval? {
        endedAt.map { max(0, $0.timeIntervalSince(startedAt)) }
    }
}

struct ChatTimelineGroup: Identifiable, Equatable {
    enum Kind: Equatable { case single, process, reconnect }
    let kind: Kind
    let rows: [ChatTimelineRowModel]
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.kind == rhs.kind && lhs.rows.elementsEqual(rhs.rows, by: ===)
    }
    // The first row owns the group, even as the second tool arrives. A group
    // growing during a stream does not replace the scroll target or its state.
    var id: String { rows[0].id }
    var status: V2TimelineItemStatus {
        if rows.contains(where: {
            $0.structure.groupKind != .reconnect && $0.structure.status.isActive
        }) { return .running }
        if kind == .process {
            // A recovered intermediate error must not paint the whole request
            // red after a later step and the final answer succeeded.
            if let last = processRows.last, last.structure.status.isFailure {
                return last.structure.status
            }
            return .done
        }
        return rows.first(where: { $0.structure.status.isFailure })?.structure.status ?? .done
    }
    var title: String {
        switch kind {
        case .single: return ""
        case .reconnect:
            let attempts = rows.compactMap { $0.structure.reconnectAttempt }
            // The full retry messages remain available in the expanded rows.
            return String(localized: "连接重试 · \(rows.count) 次") + (attempts.last.map { "（\($0)）" } ?? "")
        case .process:
            let reasoning = processRows.filter(\.structure.isReasoning).count
            let tools = processRows.filter { !$0.structure.isReasoning }.count
            let parts = [
                reasoning > 0 ? String(localized: "\(reasoning) 段思考") : nil,
                tools > 0 ? String(localized: "\(tools) 次工具调用") : nil
            ].compactMap { $0 }
            return parts.isEmpty ? String(localized: "思考过程") : parts.joined(separator: " · ")
        }
    }
    private var processRows: [ChatTimelineRowModel] {
        rows.filter(\.structure.isProcessActivity)
    }
    var isProcessActivity: Bool {
        kind == .process && !processRows.isEmpty
    }
    var isReasoningOnly: Bool {
        isProcessActivity && processRows.allSatisfy(\.structure.isReasoning)
    }
    var processTitle: String {
        guard isProcessActivity else { return title }
        if isReasoningOnly {
            return status.isActive ? String(localized: "正在思考") : String(localized: "思考过程")
        }
        return status.isActive ? String(localized: "正在处理任务") : title
    }
    var activity: TimelineActivity? {
        guard isProcessActivity,
              let startedAt = processRows.compactMap(\.structure.activityStartedAt).min()
        else { return nil }
        return TimelineActivity(startedAt: startedAt,
            endedAt: status.isActive ? nil : processRows.compactMap(\.structure.activityEndedAt).max(),
            isActive: status.isActive)
    }
}

enum TimelineGrouping {
    static func groups(_ rows: [ChatTimelineRowModel], interactionTargets: Set<String>) -> [ChatTimelineGroup] {
        var groups: [ChatTimelineGroup] = []
        var run: [ChatTimelineRowModel] = []

        func appendLegacy(_ rows: [ChatTimelineRowModel]) {
            var pending: [ChatTimelineRowModel] = []
            var pendingKind = ChatTimelineGroup.Kind.single
            func flush() {
                guard !pending.isEmpty else { return }
                groups.append(ChatTimelineGroup(kind: pending.count > 1 ? pendingKind : .single, rows: pending))
                pending = []
            }
            for row in rows {
                let kind = row.structure.groupKind
                if kind == .single {
                    flush()
                    groups.append(ChatTimelineGroup(kind: .single, rows: [row]))
                } else {
                    if pendingKind != kind { flush() }
                    pendingKind = kind
                    pending.append(row)
                }
            }
            flush()
        }

        func appendRun(_ rows: [ChatTimelineRowModel]) {
            guard !rows.isEmpty else { return }
            guard let lastActivity = rows.lastIndex(where: { $0.structure.isProcessActivity }) else {
                appendLegacy(rows)
                return
            }
            // One request owns one process block. Everything before its final
            // activity, including progress messages and retries, stays inside;
            // only the rows after that activity can be the final reply.
            groups.append(ChatTimelineGroup(kind: .process, rows: Array(rows[...lastActivity])))
            appendLegacy(Array(rows[(lastActivity + 1)...]))
        }

        for row in rows {
            // User messages, including steering follow-ups, and actionable cards
            // must remain visible. They split adjacent process blocks in order.
            let isBoundary = row.structure.role == .user || interactionTargets.contains(row.id)
            if isBoundary {
                appendRun(run)
                run.removeAll(keepingCapacity: true)
                groups.append(ChatTimelineGroup(kind: .single, rows: [row]))
            } else {
                run.append(row)
            }
        }
        appendRun(run)
        return groups
    }

    static func reconnectMessage(_ item: V2TimelineItem) -> String? {
        guard item.type == .system, item.status == .failed else { return nil }
        let raw = item.raw["content"]
        let message = TimelineText.first(raw?["details"]?["error"]?["message"], raw?["details"]?["message"], raw?["message"], raw?["text"])
        return message?.hasPrefix("Reconnecting...") == true ? message : nil
    }
}

@MainActor @Observable final class TimelineDisclosureState {
    @Observable fileprivate final class Entry { var expanded = false }
    @ObservationIgnored private var entries: [String: Entry] = [:]
    private func entry(_ id: String) -> Entry {
        if let existing = entries[id] { return existing }
        let value = Entry(); entries[id] = value; return value
    }
    // Each fold observes its own bit. Toggling one tool must not reconstruct
    // every other expanded tool's diff and output subtree.
    func isExpanded(_ id: String) -> Bool { entry(id).expanded }
    func toggle(_ id: String) { entry(id).expanded.toggle() }
}
