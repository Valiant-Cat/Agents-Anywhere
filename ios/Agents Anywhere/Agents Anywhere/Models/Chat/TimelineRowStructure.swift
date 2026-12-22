import Foundation

/// The list observes this small projection, not each row's changing token text
/// or tool output. A streaming append updates its row without regrouping history.
struct TimelineRowStructure: Equatable {
    let type: V2TimelineItemType
    let role: V2MessageRole?
    let status: V2TimelineItemStatus
    let startsTurn: Bool
    let isFileChange: Bool
    let isReasoning: Bool
    let isProcessActivity: Bool
    let isStreamingText: Bool
    let groupKind: ChatTimelineGroup.Kind
    let reconnectAttempt: String?
    let activityStartedAt: Date?
    let activityEndedAt: Date?

    init(_ item: V2TimelineItem) {
        type = item.type; role = item.role; status = item.status
        startsTurn = item.startsVisibleTurn; isFileChange = item.isFileChange
        isReasoning = item.isReasoning; isStreamingText = item.isStreamingText
        isProcessActivity = item.isReasoning || item.isFileChange
            || [.tool, .fileChange, .artifact].contains(item.type)
        activityStartedAt = isProcessActivity ? V2Timestamp.date(item.createdAt) : nil
        activityEndedAt = isProcessActivity && !item.status.isActive
            ? V2Timestamp.date(item.completedAt ?? item.updatedAt) : nil
        if TimelineGrouping.reconnectMessage(item) != nil { groupKind = .reconnect }
        else if isProcessActivity { groupKind = .process }
        else { groupKind = .single }
        reconnectAttempt = TimelineGrouping.reconnectMessage(item).flatMap { message in
            message.range(of: "\\d+\\s*/\\s*\\d+", options: .regularExpression).map { String(message[$0]) }
        }
    }
}
