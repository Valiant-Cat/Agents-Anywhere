import Foundation
import CoreGraphics
import ImageIO
import Testing
@testable import ClientCore

@Suite @MainActor struct ChatSessionPolishTests {
    private func chat(_ http: TestHTTPTransport) -> SessionChatModel {
        let repo = repository(transport: http)
        return SessionChatModel(session: repo.session(id: "session"), repository: repo,
            attachments: .init(attachmentAPI: V2AttachmentAPI(transport: http)))
    }

    @Test func serverAttachmentIDsNeverFallThroughToDeviceFS() {
        let file = V2AttachmentContent(rawContent: .object(["fileId": .string("file_uploaded"), "path": .string("photo.png")]))
        #expect(!file.readsFromDevice)
        let device = V2AttachmentContent(rawContent: .object(["fileId": .string("device-image"), "path": .string("photo.png")]))
        #expect(device.readsFromDevice)
    }

    @Test func openingKeepsTheLatestWindowWithoutFetchingAnEarlierUserMessage() async throws {
        let http = TestHTTPTransport()
        http.respond = { call in
            if call.path.hasSuffix("snapshot") {
                var snapshot = try fixtureObject("snapshot")
                var timeline = snapshot["timeline"] as! [String: Any]
                var tool = try itemObject(id: "tool", order: 100)
                tool["type"] = "tool"; tool["content"] = ["kind": "command", "command": "pwd"]
                timeline["items"] = [tool]; timeline["hasMore"] = true; snapshot["timeline"] = timeline
                return try JSONSerialization.data(withJSONObject: snapshot)
            }
            return try http.defaultResponse(call)
        }
        let model = chat(http)
        defer { model.repository.reset() }
        await model.prepareOpening()
        #expect(model.isOpeningReady && model.openingError == nil)
        #expect(model.timeline.rows.map(\.id) == ["tool"] && model.session.hasOlderItems)
        #expect(http.count("snapshot") == 1 && http.count("timeline") == 0)
    }

    @Test func openingNetworkFailureIsActionableWithoutAnEndlessLoadingPhase() async {
        let http = TestHTTPTransport()
        http.respond = { _ in throw URLError(.notConnectedToInternet) }
        let model = chat(http)
        defer { model.repository.reset() }
        await model.prepareOpening()
        #expect(model.isOpeningPrepared && model.openingError != nil && !model.isOpeningReady)
        #expect(!model.isOpeningSyncing)
    }

    @Test func connectsLiveChannelBeforeSynchronizingInitialSnapshot() async throws {
        let http = TestHTTPTransport(), snapshotGate = TestGate(), ticketGate = TestGate()
        http.respond = { call in
            if call.path.hasSuffix("snapshot") { await snapshotGate.wait() }
            return try http.defaultResponse(call)
        }
        let realtime = TestRealtimeAPI()
        realtime.ticketGate = ticketGate
        let repo = repository(transport: http, realtime: realtime)
        let model = SessionChatModel(
            session: repo.session(id: "session"),
            repository: repo,
            attachments: .init(attachmentAPI: V2AttachmentAPI(transport: http))
        )
        let running = Task { await model.runSession() }
        defer {
            running.cancel()
            ticketGate.release()
            snapshotGate.release()
            repo.reset()
        }

        try await eventually { model.session.connection == .connecting }
        #expect(model.headerStatus == .connecting)
        #expect(http.count("snapshot") == 0)
        #expect(!model.isOpeningSyncing)

        ticketGate.release()
        try await eventually { model.session.connection == .connected && model.isOpeningSyncing }
        #expect(model.headerStatus == .syncing)
        #expect(http.count("snapshot") == 1)

        snapshotGate.release()
        try await eventually {
            model.isOpeningReady && !model.isOpeningSyncing && model.headerStatus == nil
        }
    }

    @Test func backgroundResumeReconnectsBeforeResynchronizingWithoutReloadingSnapshot() async throws {
        let http = TestHTTPTransport(), realtime = TestRealtimeAPI()
        let ticketGate = TestGate(), syncGate = TestGate()
        let repo = repository(transport: http, realtime: realtime)
        let model = SessionChatModel(
            session: repo.session(id: "session"),
            repository: repo,
            attachments: .init(attachmentAPI: V2AttachmentAPI(transport: http))
        )
        let running = Task { await model.runSession() }
        defer {
            running.cancel()
            ticketGate.release()
            syncGate.release()
            repo.reset()
        }

        try await eventually {
            model.isOpeningReady && model.session.connection == .connected && model.session.runtime.isFresh
        }
        #expect(http.count("snapshot") == 1)

        repo.suspend()
        #expect(model.session.connection == .inactive)
        #expect(model.headerStatus == nil)

        realtime.ticketGate = ticketGate
        realtime.onRecover = {
            await syncGate.wait()
            return V2EventRecoveryResponse(events: [], nextCursor: "seq:10", snapshotRequired: false, serverTime: "")
        }
        repo.resume()
        #expect(model.headerStatus == .reconnecting)
        #expect(http.count("snapshot") == 1)

        ticketGate.release()
        try await eventually {
            model.session.connection == .connected && model.headerStatus == .syncing
        }
        syncGate.release()
        try await eventually { model.session.runtime.isFresh && model.headerStatus == nil }
        #expect(http.count("snapshot") == 1)
        #expect(realtime.recoveries == ["seq:10", "seq:10"])
    }

    @Test func dashboardMetadataDoesNotRestartTheSocketWhileTheFirstSnapshotIsLoading() async throws {
        let http = TestHTTPTransport(), realtime = TestRealtimeAPI(), snapshotGate = TestGate()
        http.respond = { call in
            if call.path.hasSuffix("/snapshot") { await snapshotGate.wait() }
            return try http.defaultResponse(call)
        }
        let repo = repository(transport: http, realtime: realtime)
        let session = repo.session(id: "session")
        let observations = repo.observe(sessionId: "session")
        let running = Task { for await _ in observations {} }
        defer { snapshotGate.release(); running.cancel(); repo.reset() }

        try await eventually { http.count("snapshot") == 1 && session.connection == .connected }
        let meta = try snapshot().session
        #expect(meta.connectorStatus == .online)
        for _ in 0..<3 {
            repo.applyMetadata([meta])
            #expect(session.connection == .connected)
        }
        snapshotGate.release()
        try await eventually { session.runtime.isFresh }
        #expect(realtime.tickets == 1)
        #expect(realtime.recoveries.count == 1)
    }

    @Test func onlyAcceptedDashboardPresenceChangesRestartTheSocket() async throws {
        let http = TestHTTPTransport(), realtime = TestRealtimeAPI()
        let repo = repository(transport: http, realtime: realtime)
        let session = repo.session(id: "session")
        let observations = repo.observe(sessionId: "session")
        let running = Task { for await _ in observations {} }
        defer { running.cancel(); repo.reset() }
        try await eventually { session.runtime.isFresh && session.connection == .connected }

        let raw = try fixtureObject("snapshot")
        var meta = try #require(raw["session"] as? [String: Any])
        let sequence = try #require(meta["updatedSeq"] as? Int)
        meta["connectorStatus"] = "offline"
        meta["updatedSeq"] = sequence + 1
        repo.applyMetadata([try decode(meta)])
        #expect(session.metadata?.connectorStatus == .offline)

        meta["connectorStatus"] = "online"
        meta["updatedSeq"] = sequence
        repo.applyMetadata([try decode(meta)])
        #expect(session.metadata?.connectorStatus == .offline)
        #expect(session.connection == .connected)
        #expect(realtime.tickets == 1)

        meta["updatedSeq"] = sequence + 2
        repo.applyMetadata([try decode(meta)])
        try await eventually { realtime.tickets == 2 && session.runtime.isFresh }
    }

    @Test func openingWithoutCacheKeepsTheSkeletonUntilTheSnapshotArrives() async throws {
        let http = TestHTTPTransport(), gate = TestGate()
        http.respond = { call in
            if call.path.hasSuffix("snapshot") { await gate.wait() }
            return try http.defaultResponse(call)
        }
        let model = chat(http)
        defer { model.repository.reset() }

        let opening = Task { await model.prepareOpening() }
        try await eventually { http.count("snapshot") == 1 }
        #expect(!model.isOpeningPrepared && !model.isOpeningReady)
        #expect(model.isOpeningSyncing && model.timeline.rows.isEmpty)
        #expect(model.headerStatus == nil)

        gate.release()
        await opening.value
        #expect(model.isOpeningReady && !model.isOpeningSyncing && model.openingError == nil)
        #expect(model.timeline.rows.count == 1)
    }

    @Test func cachedOpeningShowsTheFirstPageWhileTheLatestRefreshIsBlocked() async throws {
        let http = TestHTTPTransport(), gate = TestGate()
        http.respond = { call in
            if call.path.hasSuffix("snapshot") {
                var snapshot = try fixtureObject("snapshot")
                var timeline = snapshot["timeline"] as! [String: Any]
                timeline["items"] = try [3, 4].map { try itemObject(id: "item-\($0)", order: $0) }
                timeline["hasMore"] = true; snapshot["timeline"] = timeline
                return try JSONSerialization.data(withJSONObject: snapshot)
            }
            if call.path.hasSuffix("timeline") {
                let latest = call.query.contains { $0.name == "mode" && $0.value == "latest" }
                if latest { await gate.wait() }
                var page = try fixtureObject("timeline")
                let orders = latest ? [3, 4] : [1, 2]
                page["items"] = try orders.map {
                    try itemObject(id: "item-\($0)", order: $0)
                }
                page["hasMore"] = true; page["nextSeq"] = 20
                return try JSONSerialization.data(withJSONObject: page)
            }
            return try http.defaultResponse(call)
        }
        let repo = repository(transport: http,
            policy: .init(maximumSessions: 8, maximumTimelineItems: 2, catalogLifetime: 30))
        defer { repo.reset() }
        _ = try await repo.load(sessionId: "session")
        _ = try await repo.loadOlder(sessionId: "session")
        #expect(repo.cached(sessionId: "session")?.hasNewerItems == true)
        let model = SessionChatModel(session: repo.session(id: "session"), repository: repo,
            attachments: .init(attachmentAPI: V2AttachmentAPI(transport: http)))
        #expect(model.isOpeningReady && model.timeline.rows.map(\.id) == ["item-1", "item-2"])

        let opening = Task { await model.prepareOpening() }
        try await eventually {
            http.calls.contains { call in
                call.path.hasSuffix("timeline")
                    && call.query.contains { $0.name == "mode" && $0.value == "latest" }
            }
        }
        #expect(model.isOpeningReady && model.isOpeningSyncing)
        #expect(model.timeline.rows.map(\.id) == ["item-1", "item-2"])
        #expect(model.headerStatus == nil)

        gate.release()
        await opening.value
        #expect(model.isOpeningReady && !model.isOpeningSyncing && model.openingError == nil)
        #expect(model.timeline.rows.map(\.id) == ["item-3", "item-4"])
    }

    @Test func cachedOpeningStaysVisibleWhenTheLatestRefreshFails() async throws {
        let http = TestHTTPTransport()
        http.respond = { call in
            if call.path.hasSuffix("snapshot") {
                var snapshot = try fixtureObject("snapshot")
                var timeline = snapshot["timeline"] as! [String: Any]
                timeline["items"] = try [3, 4].map { try itemObject(id: "item-\($0)", order: $0) }
                timeline["hasMore"] = true; snapshot["timeline"] = timeline
                return try JSONSerialization.data(withJSONObject: snapshot)
            }
            if call.path.hasSuffix("timeline") {
                if call.query.contains(where: { $0.name == "mode" && $0.value == "history" }) {
                    var page = try fixtureObject("timeline")
                    page["items"] = try [1, 2].map { try itemObject(id: "item-\($0)", order: $0) }
                    page["hasMore"] = false
                    return try JSONSerialization.data(withJSONObject: page)
                }
                throw URLError(.notConnectedToInternet)
            }
            return try http.defaultResponse(call)
        }
        let repo = repository(transport: http,
            policy: .init(maximumSessions: 8, maximumTimelineItems: 2, catalogLifetime: 30))
        defer { repo.reset() }
        _ = try await repo.load(sessionId: "session")
        _ = try await repo.loadOlder(sessionId: "session")
        let model = SessionChatModel(session: repo.session(id: "session"), repository: repo,
            attachments: .init(attachmentAPI: V2AttachmentAPI(transport: http)))

        await model.prepareOpening()
        #expect(model.isOpeningReady && !model.isOpeningSyncing && model.openingError != nil)
        #expect(model.timeline.rows.map(\.id) == ["item-1", "item-2"])
    }

    @Test func failedOpeningRefreshDoesNotRepeatWhileTheConnectionStaysLive() async throws {
        let http = TestHTTPTransport(), realtime = TestRealtimeAPI()
        http.respond = { call in
            if call.path.hasSuffix("snapshot") {
                var snapshot = try fixtureObject("snapshot")
                var timeline = snapshot["timeline"] as! [String: Any]
                timeline["items"] = try [3, 4].map { try itemObject(id: "item-\($0)", order: $0) }
                timeline["hasMore"] = true; snapshot["timeline"] = timeline
                return try JSONSerialization.data(withJSONObject: snapshot)
            }
            if call.path.hasSuffix("timeline") {
                if call.query.contains(where: { $0.name == "mode" && $0.value == "history" }) {
                    var page = try fixtureObject("timeline")
                    page["items"] = try [1, 2].map { try itemObject(id: "item-\($0)", order: $0) }
                    page["hasMore"] = false
                    return try JSONSerialization.data(withJSONObject: page)
                }
                throw URLError(.timedOut)
            }
            return try http.defaultResponse(call)
        }
        let repo = repository(transport: http, realtime: realtime,
            policy: .init(maximumSessions: 8, maximumTimelineItems: 2, catalogLifetime: 30))
        _ = try await repo.load(sessionId: "session")
        _ = try await repo.loadOlder(sessionId: "session")
        let model = SessionChatModel(session: repo.session(id: "session"), repository: repo,
            attachments: .init(attachmentAPI: V2AttachmentAPI(transport: http)))
        let running = Task { await model.runSession() }
        defer {
            running.cancel()
            repo.reset()
        }
        func latestRefreshCount() -> Int {
            http.calls.filter { call in
                call.path.hasSuffix("timeline")
                    && call.query.contains { $0.name == "mode" && $0.value == "latest" }
            }.count
        }

        try await eventually {
            model.session.connection == .connected
                && model.openingError != nil && !model.isOpeningSyncing
        }
        #expect(latestRefreshCount() == 1)
        #expect(model.isOpeningReady && model.timeline.rows.map(\.id) == ["item-1", "item-2"])

        realtime.yield(try event("vendor.updated", seq: 11))
        try await eventually {
            repo.cached(sessionId: "session")?.lastExtensionEvent?.sequence == 11
        }
        #expect(latestRefreshCount() == 1)
    }

    @Test func cachedLargeSessionShowsTheLatestPageImmediatelyWithoutReloadingHistory() async throws {
        var timelineItems: [[String: Any]] = []
        for turn in 1...300 {
            timelineItems.append(try itemObject(
                id: "user-\(turn)",
                order: turn * 2 - 1,
                text: "Question \(turn)",
                role: "user",
                sourceType: "userMessage"
            ))
            timelineItems.append(try itemObject(
                id: "assistant-\(turn)",
                order: turn * 2,
                text: String(repeating: "Cached paragraph with `src/main.swift:42`.\n\n", count: 50)
            ))
        }
        let http = TestHTTPTransport()
        http.respond = { call in
            guard call.path.hasSuffix("snapshot") else { return try http.defaultResponse(call) }
            #expect(call.query.contains { $0.name == "turnLimit" && $0.value == "5" })
            var snapshot = try fixtureObject("snapshot")
            var timeline = snapshot["timeline"] as! [String: Any]
            timeline["items"] = timelineItems
            snapshot["timeline"] = timeline
            return try JSONSerialization.data(withJSONObject: snapshot)
        }
        let repo = repository(transport: http)
        defer { repo.reset() }
        _ = try await repo.load(sessionId: "session")
        let requests = http.calls.count
        let model = SessionChatModel(session: repo.session(id: "session"), repository: repo,
            attachments: .init(attachmentAPI: V2AttachmentAPI(transport: http)))
        // The first frame already has the latest five visible turns.
        #expect(model.isOpeningReady && model.timeline.rows.count == 10)
        #expect(model.timeline.rows.first?.id == "user-296" && model.timeline.rows.last?.id == "assistant-300")
        #expect(http.calls.count == requests)
        await model.prepareOpening()
        #expect(model.isOpeningReady && model.timeline.rows.count == 10)
        #expect(model.timeline.rows.first?.id == "user-296" && model.timeline.rows.last?.id == "assistant-300")
        #expect(model.session.hasOlderItems)
        #expect(http.calls.count == requests)
    }

    @Test func openingPublishesStreamingAndOptimisticHandoffWithoutAScrollAcknowledgement() throws {
        let first: V2TimelineItem = try decode(itemObject(id: "reply", text: "Initial reply"))
        let updated: V2TimelineItem = try decode(itemObject(id: "reply", revision: 2, text: "Initial reply with more content"))
        let echo: V2TimelineItem = try decode(itemObject(id: "echo", order: 2, text: "Question", clientID: "local"))
        let pending = V2PendingMessage(id: "local", content: "Question", attachmentIDs: [])
        let timeline = SessionTimelinePresentation()
        timeline.presentOpening([first], pendingMessages: [pending])
        let row = try #require(timeline.rows.first)
        timeline.stage([updated, echo], animate: false)
        timeline.flush(now: 1)
        timeline.synchronizePending([])
        #expect(timeline.rows.first === row && row.text == "Initial reply with more content")
        #expect(timeline.rows.last?.id == "echo" && timeline.pendingMessages.isEmpty)
    }

    @Test func openingRealtimeReachesPresentationWhileTheViewIsStillScrolling() async throws {
        let http = TestHTTPTransport(), realtime = TestRealtimeAPI()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let session = repo.session(id: "session")
        let model = SessionChatModel(session: session, repository: repo,
            attachments: .init(attachmentAPI: V2AttachmentAPI(transport: http)))
        await model.prepareOpening()
        #expect(model.isOpeningReady)
        let updates = Task { await model.timeline.run(sessionID: session.id, repository: repo) }
        defer { updates.cancel() }
        try await eventually { session.runtime.isFresh }
        realtime.yield(try event("timeline.item_created", seq: 11, payload: ["item": itemObject(id: "next", order: 2, seq: 11)]))
        try await eventually { model.timeline.rows.contains { $0.id == "next" } }
    }

    @Test func optimisticAttachmentMetadataAndPreviewsSurviveReorderedOrSparseEchoes() throws {
        let store = ChatAttachmentStore()
        let first = ChatAttachment(id: "a", name: "first.png", data: Data([1]), mediaType: "image/png", previewData: Data([11]))
        let second = ChatAttachment(id: "b", name: "second.pdf", data: Data([2, 3]), mediaType: "application/pdf")
        store.remember([first, second], clientID: "message")
        let sparse = V2AttachmentContent(rawContent: .object(["fileId": .string("local:a"), "name": .null]))
        let files = store.resolve([second.content, sparse], clientID: "message")
        #expect(files[0].content.name == "second.pdf" && files[0].previewData == nil)
        #expect(files[1].content.name == "first.png" && files[1].previewData == Data([11]))
        #expect(store.resolve([], clientID: "message").count == 2)
        let unknown = V2AttachmentContent(rawContent: .object(["fileId": .string("another-file")]))
        #expect(store.resolve([unknown], clientID: "message")[0].previewData == nil)
    }

    @Test func previewCacheIsBoundedAndClearedWithTheSession() {
        let store = ChatAttachmentStore(byteLimit: 4)
        let first = V2AttachmentContent(rawContent: .object(["fileId": .string("first")]))
        let second = V2AttachmentContent(rawContent: .object(["fileId": .string("second")]))
        store.cache(Data([1, 2, 3]), for: first)
        store.cache(Data([4, 5, 6]), for: second)
        #expect(store.preview(for: first) == nil && store.preview(for: second) == Data([4, 5, 6]))
        store.clear()
        #expect(store.preview(for: second) == nil)
    }

    @Test func deviceImagesAndUploadedAttachmentsChooseDifferentReadRoutes() {
        let device = V2AttachmentContent(rawContent: .object(["fileId": .string("artifact"), "path": .string("out/chart.png"), "root": .string("/repo")]))
        let uploaded = V2AttachmentContent(rawContent: .object(["fileId": .string("file_upload"), "path": .string("out/chart.png"),
            "openUrl": .string("/api/v2/sessions/session/attachments/file_upload/open"), "mediaType": .string("image/png")]))
        #expect(device.isImage && device.readsFromDevice && device.root == "/repo")
        #expect(uploaded.isImage && !uploaded.readsFromDevice)
        #expect(ChatImageThumbnail.make(data: Data("not an image".utf8)) == nil)
    }

    @Test func conversationImagesStayAtNaturalSizeUntilTheyReachPreviewBounds() {
        #expect(ChatImageDisplay.fittedSize(for: CGSize(width: 120, height: 80)) == CGSize(width: 120, height: 80))
        let portrait = ChatImageDisplay.fittedSize(for: CGSize(width: 300, height: 1200))
        let landscape = ChatImageDisplay.fittedSize(for: CGSize(width: 1200, height: 300))
        #expect(portrait == CGSize(width: 70, height: 280))
        #expect(landscape == CGSize(width: 320, height: 80))
        #expect(ChatImageDisplay.fittedSize(for: .zero) == .zero)
    }

    @Test func deviceThumbnailUsesFSReadAndItsCachedPreviewWorksOffline() async throws {
        let context = try #require(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.7, blue: 0.3, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let bytes = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(bytes, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        let http = TestHTTPTransport()
        let repo = repository(transport: http)
        defer { repo.reset() }
        _ = try await repo.load(sessionId: "session")
        let session = repo.session(id: "session")
        let connector = try #require(session.metadata?.connectorId)
        let model = SessionChatModel(session: session, repository: repo,
            attachments: .init(attachmentAPI: V2AttachmentAPI(transport: http)),
            files: .init(connectorAPI: V2ConnectorAPI(transport: http), serverURL: URL(string: "https://example.test")!))
        http.respond = { call in
            #expect(call.path == "/connectors/\(connector)/fs/read" && call.method == .post)
            #expect(call.query.contains { $0.name == "root" && $0.value == "/custom-root" })
            #expect(call.body?["path"] == .string("chart.png"))
            return try JSONSerialization.data(withJSONObject: ["ok": true, "result": ["name": "chart.png", "size": bytes.length,
                "downloadUrl": "/api/v2/connectors/\(connector)/fs/transfers/image"]])
        }
        http.onDownload = { _ in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try (bytes as Data).write(to: url)
            return url
        }
        let file = V2AttachmentContent(rawContent: .object(["fileId": .string("device-image"),
            "path": .string("chart.png"), "root": .string("/custom-root")]))
        let preview = try #require(await model.thumbnail(for: file))
        #expect(!preview.isEmpty && http.count("fs/read") == 1)
        repo.updateConnectivity(.init(availability: .offline))
        #expect(try await model.thumbnail(for: file) == preview)
        #expect(http.count("fs/read") == 1)
    }

    @Test func attachmentSendIsVisibleBeforeUploadAndUploadFailureNeverSendsAMessage() async throws {
        let http = TestHTTPTransport(); let repo = repository(transport: http); let gate = TestGate()
        defer { repo.reset() }
        let model = repo.session(id: "session")
        let connection = Task { await model.connect() }; defer { connection.cancel() }
        try await eventually { model.canSend }
        let timeline = SessionTimelinePresentation()
        let presenting = Task { await timeline.run(sessionID: model.id, repository: repo) }
        defer { presenting.cancel() }
        model.draft = "Photo"; model.composer.attachments = [.init(name: "photo.png", data: Data([1]), mediaType: "image/png", previewData: Data([2]))]
        var uploading = false
        let send = Task { await model.sendDraft { _ in uploading = true; await gate.wait(); throw URLError(.timedOut) } }
        try await eventually { uploading && timeline.pendingMessages.count == 1 }
        #expect(model.draft.isEmpty && timeline.pendingMessages[0].attachments.first?.previewData == Data([2]))
        #expect(http.count("messages") == 0)
        gate.release(); let pending = try #require(await send.value)
        guard case .rejected = pending.delivery else { Issue.record("Upload failure must be a definite unsent message"); return }
        #expect(model.draft == "Photo" && model.composer.attachments.count == 1 && http.count("messages") == 0)
    }

    @Test func sendingClearsImmediatelyAndAFailedWriteRestoresTheAttachmentDraft() async throws {
        let http = TestHTTPTransport(), realtime = TestRealtimeAPI(), gate = TestGate()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let session = repo.session(id: "session"), connection = Task { await repo.session(id: "session").connect() }
        defer { connection.cancel() }
        try await eventually { session.canSend }
        http.respond = { call in
            if call.path.hasSuffix("messages") { await gate.wait(); throw URLError(.timedOut) }
            return try http.defaultResponse(call)
        }
        let file = ChatAttachment(name: "photo.png", data: Data([1]), mediaType: "image/png", previewData: Data([2]))
        session.draft = "Look"; session.composer.attachments = [file]; session.draftAttachmentIDs = ["file_uploaded"]
        let send = Task { await session.sendDraft() }
        try await eventually { http.count("messages") == 1 }
        #expect(session.draft.isEmpty && session.composer.attachments.isEmpty)
        #expect(session.pendingMessages.first?.attachments.first?.previewData == Data([2]))
        gate.release(); _ = await send.value
        #expect(session.draft == "Look" && session.composer.attachments == [file])
        #expect(http.count("messages") == 1)
    }

    @Test func echoCannotEraseANewDraftEvenWhenItsTextMatchesTheSentMessage() async throws {
        let http = TestHTTPTransport(), realtime = TestRealtimeAPI(), gate = TestGate()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let session = repo.session(id: "session"), connection = Task { await repo.session(id: "session").connect() }
        defer { connection.cancel() }
        try await eventually { session.canSend }
        http.respond = { call in if call.path.hasSuffix("messages") { await gate.wait() }; return try http.defaultResponse(call) }
        session.draft = "Same text"
        let send = Task { await session.sendDraft() }
        try await eventually { http.count("messages") == 1 }
        let pending = try #require(session.pendingMessages.first)
        session.draft = "Same text"
        realtime.yield(try event("timeline.item_created", seq: 11, payload: ["item": itemObject(id: "echo", order: 2, seq: 11, clientID: pending.id)]))
        try await eventually { pending.delivery == .confirmed }
        gate.release(); _ = await send.value
        #expect(session.draft == "Same text")
    }
}
