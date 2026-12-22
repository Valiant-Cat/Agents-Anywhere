import Foundation
import Testing
@testable import ClientCore

@Suite struct ChatLayoutStabilityTests {
    @Test func repeatedLayoutQueriesReuseMeasurementUntilContentChanges() {
        var cache = MarkdownMeasurementCache()
        var calls = 0
        for _ in 0..<120 {
            let size = cache.size(proposedWidth: 354) {
                calls += 1
                return CGSize(width: 354, height: 800)
            }
            #expect(size.height == 800)
        }
        #expect(calls == 1)
        cache.invalidate()
        let appended = cache.size(proposedWidth: 354) {
            calls += 1
            return CGSize(width: 354, height: 840)
        }
        #expect(calls == 2)
        #expect(appended.height == 840)
    }

    @Test func measurementProbesAndRotationCannotReuseAnotherWidthsHeight() {
        var cache = MarkdownMeasurementCache()
        for (width, height): (CGFloat?, CGFloat) in [(354, 800), (nil, 40), (0, 2000), (700, 400)] {
            #expect(cache.size(proposedWidth: width) { CGSize(width: width ?? 1000, height: height) }.height == height)
        }
        #expect(cache.size(proposedWidth: 354) { Issue.record("Lost the measured phone width"); return .zero }.height == 800)
        cache.invalidate()
        #expect(cache.size(proposedWidth: 354) { CGSize(width: 354, height: 1000) }.height == 1000)
    }

    @Test func intrinsicWidthOscillationCannotChangeTheColumnOrItsHeightReservation() {
        var sizing = MarkdownBlockSizing()
        let width = CGFloat(1063) / 3
        let height = CGFloat(352) / 3
        for intrinsicWidth in [347, width, 347, width, 347, width] {
            let result = sizing.size(proposedWidth: width,
                naturalSize: CGSize(width: intrinsicWidth, height: height), displayScale: 3)
            #expect(result == CGSize(width: width, height: height))
        }
        // A fragment can briefly lose a line while its asynchronous text layout
        // refreshes. Changing its intrinsic width must not reset that reservation.
        let shorter = sizing.size(proposedWidth: width,
            naturalSize: CGSize(width: 347, height: height - 24), displayScale: 3)
        #expect(shorter.height == height)
    }

    @Test func layoutProbesDoNotPoisonTheHeightForTheVisibleColumn() {
        var sizing = MarkdownBlockSizing()
        _ = sizing.size(proposedWidth: 354, naturalSize: CGSize(width: 347, height: 118), displayScale: 3)
        for proposal: CGFloat? in [0, 1, nil, .infinity, 100] {
            _ = sizing.size(proposedWidth: proposal, naturalSize: CGSize(width: 90, height: 800), displayScale: 3)
        }
        let result = sizing.size(proposedWidth: 354, naturalSize: CGSize(width: 354, height: 0), displayScale: 3)
        #expect(result == CGSize(width: 354, height: 118))
    }

    @Test func actualSplitWidthChangesReflowImmediatelyInBothDirections() {
        var sizing = MarkdownBlockSizing()
        let narrow = sizing.size(proposedWidth: 350, naturalSize: CGSize(width: 340, height: 240), displayScale: 2)
        let wide = sizing.size(proposedWidth: 700, naturalSize: CGSize(width: 690, height: 120), displayScale: 2)
        let narrowAgain = sizing.size(proposedWidth: 350, naturalSize: CGSize(width: 345, height: 240), displayScale: 2)
        #expect(narrow == narrowAgain)
        #expect(wide == CGSize(width: 700, height: 120))
        #expect(narrow == CGSize(width: 350, height: 240))
    }

    @Test func streamingGrowsAndARecreatedLayoutCanShrink() {
        var sizing = MarkdownBlockSizing()
        for height: CGFloat in [24, 48, 0, 72, 48] {
            let result = sizing.size(proposedWidth: 350, naturalSize: CGSize(width: 300, height: height), displayScale: 3)
            #expect(result.height >= height)
        }
        #expect(sizing.size(proposedWidth: 350, naturalSize: .zero, displayScale: 3).height == 72)
        // A font environment change or authoritative replacement recreates the
        // layout cache; the old height is not a permanent gap in corrected text.
        sizing = MarkdownBlockSizing()
        #expect(sizing.size(proposedWidth: 350, naturalSize: CGSize(width: 300, height: 24), displayScale: 3).height == 24)
    }

    @Test func statusRecoveryDoesNotInventOfflineOrKeepCachedActivity() throws {
        let chat = makeChat()
        defer { chat.repository.reset() }
        try update(chat, status: .running, fresh: false)
        #expect(chat.headerStatus == .syncing)
        try update(chat, status: .running, fresh: false,
            failure: V2ClientFailure(kind: .invalidResponse, message: "Invalid data"))
        #expect(chat.headerStatus == nil)
        try update(chat, status: .idle)
        #expect(chat.headerStatus == nil)
        try update(chat, status: .running)
        #expect(chat.headerStatus == nil)
        try update(chat, status: .stopping)
        #expect(chat.headerStatus == .stopping)
        try update(chat, status: .waitingApproval)
        #expect(chat.headerStatus == .waitingForResponse)
    }

    @Test func assistantTypingIndicatorTracksOnlyAnUnansweredLiveTurn() throws {
        let chat = makeChat()
        defer { chat.repository.reset() }
        let olderReply = try itemObject(id: "older-reply", order: 1, text: "Earlier answer", role: "assistant")
        let user = try itemObject(
            id: "user", order: 2, text: "Question", role: "user",
            sourceType: "userMessage"
        )
        let emptyReply = try itemObject(
            id: "reply", order: 3, text: "", role: "assistant", status: "running"
        )
        let reply = try itemObject(id: "reply", order: 3, text: "Answer", role: "assistant")
        var reasoning = try itemObject(id: "reasoning", order: 3, text: "", role: "assistant")
        reasoning["type"] = "reasoning"
        reasoning["content"] = ["summaries": [["text": "Thinking"]]]
        var tool = try itemObject(id: "tool", order: 3)
        tool["type"] = "tool"
        tool["content"] = ["name": "shell", "input": ["command": "pwd"]]

        try present([olderReply, user], in: chat)
        for status: V2RuntimeStatus in [.running, .pending, .waiting] {
            try update(chat, status: status)
            #expect(chat.showsAssistantTypingIndicator)
        }
        try present([olderReply, user, emptyReply], in: chat)
        #expect(chat.showsAssistantTypingIndicator)
        try update(chat, status: .waitingApproval)
        #expect(!chat.showsAssistantTypingIndicator)
        try update(chat, status: .running, networkOffline: true)
        #expect(!chat.showsAssistantTypingIndicator)

        try update(chat, status: .running)
        try present([olderReply, user, reply], in: chat)
        #expect(!chat.showsAssistantTypingIndicator)
        try present([olderReply, user, reasoning], in: chat)
        #expect(!chat.showsAssistantTypingIndicator)
        try present([olderReply, user, tool], in: chat)
        #expect(!chat.showsAssistantTypingIndicator)
        try update(chat, status: .idle)
        try present([user], in: chat)
        #expect(!chat.showsAssistantTypingIndicator)
    }

    @Test func activeTaskElapsedAppearsOnlyAfterVisibleAssistantContentWhileRunning() throws {
        let chat = makeChat()
        defer { chat.repository.reset() }
        var earlierUser = try itemObject(
            id: "earlier-user", order: 1, text: "Earlier", role: "user", sourceType: "userMessage"
        )
        earlierUser["createdAt"] = "2026-09-05T11:58:00Z"
        var user = try itemObject(
            id: "user", order: 2, text: "Question", role: "user", sourceType: "userMessage"
        )
        user["createdAt"] = "2026-09-05T12:00:00Z"
        let emptyReply = try itemObject(
            id: "empty-reply", order: 3, text: "", role: "assistant", status: "running"
        )
        let reply = try itemObject(id: "reply", order: 3, text: "Answer", role: "assistant")
        var reasoning = try itemObject(id: "reasoning", order: 3, text: "", role: "assistant")
        reasoning["type"] = "reasoning"
        reasoning["content"] = ["summaries": [["text": "Thinking"]]]
        var tool = try itemObject(id: "tool", order: 3)
        tool["type"] = "tool"
        tool["content"] = ["name": "shell", "input": ["command": "pwd"]]

        let unfinished = [earlierUser, user]
        try update(chat, status: .running, items: unfinished)
        try present(unfinished, in: chat)
        #expect(chat.activeTaskStartedAt == V2Timestamp.date("2026-09-05T12:00:00Z"))
        #expect(chat.showsAssistantTypingIndicator)
        #expect(!chat.showsActiveTaskElapsed)

        for item in [emptyReply, reply, reasoning, tool] {
            let items = [earlierUser, user, item]
            try update(chat, status: .running, items: items)
            try present(items, in: chat)
            if item["id"] as? String == "empty-reply" {
                #expect(chat.showsAssistantTypingIndicator)
                #expect(!chat.showsActiveTaskElapsed)
            } else {
                #expect(!chat.showsAssistantTypingIndicator)
                #expect(chat.showsActiveTaskElapsed)
            }
        }

        for status: V2RuntimeStatus in [.idle, .pending, .waiting] {
            try update(chat, status: status, items: [earlierUser, user, reply])
            #expect(chat.activeTaskStartedAt == nil)
            #expect(!chat.showsActiveTaskElapsed)
        }
    }

    @Test func processFoldOwnsTimingForTheCurrentTurn() throws {
        let chat = makeChat()
        defer { chat.repository.reset() }
        var user = try itemObject(
            id: "user", order: 2, text: "Question", role: "user", sourceType: "userMessage"
        )
        user["createdAt"] = "2026-09-05T12:00:00Z"
        var reasoning = try itemObject(
            id: "reasoning", order: 3, text: "", role: "assistant", status: "running"
        )
        reasoning["type"] = "reasoning"
        reasoning["createdAt"] = "2026-09-05T12:00:02Z"
        reasoning["updatedAt"] = "2026-09-05T12:00:04Z"
        reasoning["completedAt"] = NSNull()
        reasoning["content"] = ["summaries": [["text": "Thinking"]]]

        let activeItems = [user, reasoning]
        try update(chat, status: .running, items: activeItems)
        try present(activeItems, in: chat)
        let activeGroups = TimelineGrouping.groups(chat.timeline.rows, interactionTargets: [])
        #expect(activeGroups.last?.kind == .process)
        #expect(chat.currentProcessGroupID(in: activeGroups) == "reasoning")

        var completedReasoning = reasoning
        completedReasoning["status"] = "done"
        completedReasoning["updatedAt"] = "2026-09-05T12:00:05Z"
        completedReasoning["completedAt"] = "2026-09-05T12:00:05Z"
        let reply = try itemObject(
            id: "reply", order: 4, text: "Answer", role: "assistant", status: "running"
        )
        let answeredItems = [user, completedReasoning, reply]
        try update(chat, status: .running, items: answeredItems)
        try present(answeredItems, in: chat)
        let answeredGroups = TimelineGrouping.groups(chat.timeline.rows, interactionTargets: [])
        #expect(answeredGroups.map(\.kind) == [.single, .process, .single])
        #expect(chat.showsActiveTaskElapsed)
        #expect(chat.currentProcessGroupID(in: answeredGroups) == "reasoning")

        let textOnlyItems = [user, reply]
        try update(chat, status: .running, items: textOnlyItems)
        try present(textOnlyItems, in: chat)
        let textOnlyGroups = TimelineGrouping.groups(chat.timeline.rows, interactionTargets: [])
        #expect(chat.showsActiveTaskElapsed)
        #expect(chat.currentProcessGroupID(in: textOnlyGroups) == nil)
    }

    @Test func sendingBubbleSuppressesTypingUntilServerAcceptsMessage() throws {
        let chat = makeChat()
        defer { chat.repository.reset() }
        try present([
            try itemObject(id: "earlier-user", order: 1, text: "Earlier", role: "user", sourceType: "userMessage"),
            try itemObject(id: "earlier-reply", order: 2, text: "Earlier answer", role: "assistant"),
        ], in: chat)
        let pending = V2PendingMessage(id: "local", content: "Hello", attachmentIDs: [])
        chat.session.stage(pending)
        chat.timeline.synchronizePending(chat.session.pendingMessages)
        try update(chat, status: .running)
        #expect(chat.timeline.pendingMessages.count == 1)
        #expect(!chat.showsAssistantTypingIndicator)

        pending.update(.accepted)
        // The accepted bubble is already newer than the completed turn above,
        // so waiting feedback must not wait for its server echo.
        #expect(chat.showsAssistantTypingIndicator)

        try update(chat, status: .idle)
        #expect(chat.showsAssistantTypingIndicator)

        pending.update(.uncertain(V2ClientFailure(kind: .transient, message: "Timed out")))
        #expect(chat.showsAssistantTypingIndicator)
    }

    @Test func acceptedEchoHandoffDoesNotBlinkTypingBeforeRowsPublish() throws {
        let chat = makeChat()
        defer { chat.repository.reset() }
        let earlierUser = try itemObject(
            id: "earlier-user", order: 1, text: "Earlier", role: "user", sourceType: "userMessage"
        )
        let earlierReply = try itemObject(
            id: "earlier-reply", order: 2, text: "Earlier answer", role: "assistant"
        )
        try present([earlierUser, earlierReply], in: chat)

        let pending = V2PendingMessage(id: "local", content: "Hello", attachmentIDs: [])
        chat.session.stage(pending)
        chat.timeline.synchronizePending(chat.session.pendingMessages)
        pending.update(.accepted)
        try update(chat, status: .running)
        #expect(chat.showsAssistantTypingIndicator)

        let echo = try itemObject(
            id: "echo", order: 3, text: "Hello", clientID: pending.id
        )
        try update(chat, status: .running, items: [earlierUser, earlierReply, echo])
        // The authoritative projection has already replaced the local bubble,
        // while the visible row batch still ends at the previous turn.
        #expect(chat.session.pendingMessages.isEmpty)
        #expect(chat.timeline.rows.last?.id == "earlier-reply")
        #expect(chat.showsAssistantTypingIndicator)
        #expect(!chat.showsActiveTaskElapsed)

        try present([earlierUser, earlierReply, echo], in: chat)
        #expect(chat.timeline.rows.last?.id == "echo")
        #expect(chat.showsAssistantTypingIndicator)
        #expect(!chat.showsActiveTaskElapsed)

        let reply = try itemObject(
            id: "reply", order: 4, text: "Answer", role: "assistant"
        )
        try update(chat, status: .running, items: [earlierUser, earlierReply, echo, reply])
        #expect(chat.showsAssistantTypingIndicator)
        #expect(!chat.showsActiveTaskElapsed)
        try present([earlierUser, earlierReply, echo, reply], in: chat)
        #expect(!chat.showsAssistantTypingIndicator)
        #expect(chat.showsActiveTaskElapsed)
    }

    @Test func offlineTakesPriorityAndConnectionStatesRemainVisible() throws {
        let chat = makeChat()
        defer { chat.repository.reset() }
        try update(chat, status: .waitingApproval, fresh: false, networkOffline: true)
        #expect(chat.headerStatus == .networkOffline)
        try update(chat, status: .running, fresh: false, deviceOffline: true)
        #expect(chat.headerStatus == .deviceOffline)
        try update(chat, status: .idle, fresh: false, connection: .connecting)
        #expect(chat.headerStatus == .connecting)
        #expect(chat.headerStatus?.title == "正在连接…")
        #expect(chat.headerStatus?.isProgress == true)
        try update(chat, status: .idle, fresh: false, connection: .reconnecting)
        #expect(chat.headerStatus == .reconnecting)
        #expect(chat.headerStatus?.title == "正在重连…")
        #expect(chat.headerStatus?.isProgress == true)
        try update(chat, status: .idle, fresh: false, connection: .reconnecting,
            failure: V2ClientFailure(kind: .transient, message: "Connection lost"))
        #expect(chat.headerStatus == .reconnecting)
        try update(chat, status: .idle, connection: .offline)
        #expect(chat.headerStatus == .networkOffline)
        try update(chat, status: .running, fresh: false, connection: .inactive)
        #expect(chat.headerStatus == nil)
    }

    @Test func runtimeReasonRemainsAvailableWithoutAddingAMessage() throws {
        let chat = makeChat()
        defer { chat.repository.reset() }
        try update(chat, status: .blocked, reason: "等待设备上的登录流程")
        #expect(chat.headerStatus == .information("等待设备上的登录流程"))
        #expect(chat.headerStatus?.detail == "等待设备上的登录流程")
    }

    private func makeChat() -> SessionChatModel {
        let http = TestHTTPTransport()
        let repo = repository(transport: http)
        return SessionChatModel(session: repo.session(id: "session"), repository: repo,
            attachments: .init(attachmentAPI: V2AttachmentAPI(transport: http)))
    }

    private func update(_ chat: SessionChatModel, status: V2RuntimeStatus, fresh: Bool = true,
        networkOffline: Bool = false, deviceOffline: Bool = false,
        connection: V2SessionConnectionState = .connected, failure: V2ClientFailure? = nil, reason: String? = nil,
        items: [[String: Any]]? = nil) throws {
        var raw = try fixtureObject("snapshot")
        var state = raw["state"] as! [String: Any]
        state["status"] = status.rawValue
        state["statusReason"] = reason
        raw["state"] = state
        var meta = raw["session"] as! [String: Any]
        meta["connectorStatus"] = deviceOffline ? "offline" : "online"
        raw["session"] = meta
        if let items {
            var timeline = raw["timeline"] as! [String: Any]
            timeline["items"] = items
            raw["timeline"] = timeline
        }
        var data = V2SessionData(snapshot: try decode(raw))
        data.liveStateIsFresh = fresh
        data.notices = []
        chat.session.update(V2SessionObservation(sessionId: "session", data: data, connection: connection, error: failure),
            network: V2NetworkStatus(availability: networkOffline ? .offline : .online))
    }

    private func present(_ items: [[String: Any]], in chat: SessionChatModel) throws {
        let timelineItems = try items.map { try decode($0, as: V2TimelineItem.self) }
        chat.timeline.presentOpening(timelineItems, pendingMessages: chat.session.pendingMessages)
    }
}
