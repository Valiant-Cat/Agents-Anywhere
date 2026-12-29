import Foundation
import Observation
import Synchronization
import Testing
@testable import ClientCore

@Suite @MainActor struct SessionRepositoryTests {
    @Test func coldOpeningUsesTheListedTitleUntilDetailsArrive() async throws {
        let repo = repository(transport: TestHTTPTransport())
        defer { repo.reset() }
        let model = repo.session(id: "session")
        #expect(model.metadata == nil)
        #expect(model.displayTitle(fallback: "https://onetaphome.com/") == "https://onetaphome.com/")
        #expect(model.displayTitle(fallback: "Renamed in sidebar") == "Renamed in sidebar")
        #expect(model.displayTitle(fallback: " \n") == model.displayTitle(fallback: nil))
        _ = try await repo.load(sessionId: "session")
        let title = try #require(model.metadata?.title)
        #expect(!title.isEmpty)
        #expect(model.displayTitle(fallback: "Old sidebar title") == title)
    }

    @Test func openingStartsWithFiveTurnsAndExplicitHistoryAccumulatesAgain() async throws {
        func turnItems(_ turns: Range<Int>) throws -> [[String: Any]] {
            var items: [[String: Any]] = []
            for turn in turns {
                items.append(try itemObject(
                    id: "user-\(turn)",
                    order: turn * 2 - 1,
                    text: "Question \(turn)",
                    role: "user",
                    sourceType: "userMessage"
                ))
                items.append(try itemObject(
                    id: "assistant-\(turn)",
                    order: turn * 2,
                    text: "Answer \(turn)"
                ))
            }
            return items
        }
        let http = TestHTTPTransport()
        http.respond = { call in
            if call.path.hasSuffix("snapshot") {
                #expect(call.query.contains { $0.name == "limit" && $0.value == "100" })
                #expect(call.query.contains { $0.name == "turnLimit" && $0.value == "5" })
                var response = try fixtureObject("snapshot")
                var timeline = response["timeline"] as! [String: Any]
                // Exercise the fallback for Servers that predate turnLimit.
                timeline["items"] = try turnItems(1..<18)
                timeline["hasMore"] = true
                response["timeline"] = timeline
                return try JSONSerialization.data(withJSONObject: response)
            }
            if call.path.hasSuffix("timeline") {
                #expect(call.query.contains { $0.name == "limit" && $0.value == "100" })
                #expect(call.query.contains { $0.name == "turnLimit" && $0.value == "5" })
                let before = try #require(call.query.first { $0.name == "beforeOrderSeq" }?.value.flatMap(Int.init))
                let earlierTurns = (before - 1) / 2
                let items = try turnItems(1..<(earlierTurns + 1))
                return try JSONSerialization.data(withJSONObject: ["sessionId": "session", "items": items,
                    "nextSeq": 1000, "hasMore": false])
            }
            return try http.defaultResponse(call)
        }
        let repo = repository(transport: http)
        defer { repo.reset() }
        let initial = try await repo.open(sessionId: "session")
        #expect(initial.items.map(\.orderSeq) == Array(25...34))
        _ = try await repo.loadOlder(sessionId: "session")
        let accumulated = try await repo.loadOlder(sessionId: "session")
        #expect(accumulated.items.map(\.orderSeq) == Array(5...34))
        let all = try await repo.loadOlder(sessionId: "session")
        #expect(all.items.map(\.orderSeq) == Array(1...34) && !all.hasOlderItems)
        let requests = http.calls.count
        let reopened = try await repo.open(sessionId: "session")
        #expect(reopened.items.map(\.orderSeq) == Array(25...34))
        #expect(reopened.hasOlderItems && !reopened.hasNewerItems && reopened.cursor == initial.cursor)
        #expect(http.calls.count == requests)
        let older = try await repo.loadOlder(sessionId: "session")
        #expect(older.items.map(\.orderSeq) == Array(15...34))
        #expect(http.calls.last?.query.contains { $0.name == "beforeOrderSeq" && $0.value == "25" } == true)
    }

    @Test func cachedModelLookupDoesNotSubscribeItsCallerToHistoricalRows() async throws {
        let http = TestHTTPTransport(), realtime = TestRealtimeAPI()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session")
        let connection = Task { await model.connect() }
        defer { connection.cancel() }
        try await eventually { model.connection == .connected && model.runtime.isFresh }
        let row = try #require(model.timeline.first)
        let invalidated = Mutex(false)
        let same = withObservationTracking {
            repo.session(id: "session")
        } onChange: { invalidated.withLock { $0 = true } }
        #expect(same === model)
        realtime.yield(try event("timeline.item_updated", seq: 11,
            payload: ["item": itemObject(revision: 2, seq: 11, text: String(repeating: "Long reply. ", count: 2000))]))
        try await eventually { row.value.revision == 2 }
        #expect(!invalidated.withLock { $0 }, "Sidebar model lookup must not observe every message payload")
        #expect(model.timeline.first === row)
        #expect(repo.session(id: "session") === model)
    }

    @Test func concurrentLoadsShareRequestAndSessionIdentity() async throws {
        let http = TestHTTPTransport(); let gate = TestGate()
        http.respond = { call in await gate.wait(); return try http.defaultResponse(call) }
        let repo = repository(transport: http)
        defer { repo.reset() }
        let model = repo.session(id: "session")
        let first = Task { try await repo.load(sessionId: "session") }
        let second = Task { try await repo.load(sessionId: "session") }
        try await eventually { http.count("snapshot") == 1 }
        gate.release()
        _ = try await first.value; _ = try await second.value
        #expect(http.count("snapshot") == 1)
        #expect(repo.session(id: "session") === model)
        #expect(model.timeline.count == 1)
        #expect(!model.runtime.isFresh)
    }

    @Test func realtimeSubscriptionCompletesBeforeInitialSnapshot() async throws {
        let http = TestHTTPTransport(), gate = TestGate(), realtime = TestRealtimeAPI()
        http.respond = { call in
            if call.path.hasSuffix("snapshot") { await gate.wait() }
            return try http.defaultResponse(call)
        }
        let repo = repository(transport: http, realtime: realtime)
        let model = repo.session(id: "session")
        let connection = Task { await model.connect() }
        defer {
            gate.release()
            connection.cancel()
            repo.reset()
        }

        try await eventually { http.count("snapshot") == 1 }
        #expect(model.connection == .connected)
        #expect(!model.runtime.isFresh)

        gate.release()
        try await eventually { model.timeline.count == 1 && model.runtime.isFresh }
        #expect(model.connection == .connected)
    }

    @Test func observePublishesConnectionPhaseBeforeItsFirstRead() {
        let http = TestHTTPTransport(), realtime = TestRealtimeAPI(), gate = TestGate()
        realtime.ticketGate = gate
        let repo = repository(transport: http, realtime: realtime)
        let model = repo.session(id: "session")
        let observations = repo.observe(sessionId: "session")
        defer {
            gate.release()
            repo.reset()
        }

        #expect(model.connection == .connecting)
        #expect(http.count("snapshot") == 0)
        withExtendedLifetime(observations) {}
    }

    @Test func observersShareSocketRecoverAfterSubscribeAndKeepRowIdentity() async throws {
        let http = TestHTTPTransport(); let realtime = TestRealtimeAPI()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session")
        let one = Task { await model.connect() }; let two = Task { await model.connect() }
        defer { one.cancel(); two.cancel() }
        try await eventually { model.connection == .connected && model.runtime.isFresh }
        #expect(realtime.tickets == 1)
        #expect(realtime.recoveries == ["seq:10"])
        #expect(model.canSend)
        let row = try #require(model.timeline.first)
        realtime.yield(try event("timeline.item_updated", seq: 11, payload: ["item": itemObject(revision: 2, seq: 11)]))
        try await eventually { row.value.revision == 2 }
        #expect(model.timeline.first === row)
        one.cancel(); _ = await one.result
        #expect(model.connection == .connected)
        two.cancel(); _ = await two.result
        try await eventually { model.connection == .inactive }
        #expect(!model.runtime.isFresh)
    }

    @Test func offlineRetainsDataAndDraftThenReconnectsWithFreshTicketAndCursor() async throws {
        let http = TestHTTPTransport(); let realtime = TestRealtimeAPI()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session"); let task = Task { await model.connect() }
        defer { task.cancel() }
        try await eventually { model.connection == .connected && model.runtime.isFresh }
        model.draft = "Unsent"
        realtime.yield(try event("timeline.item_created", seq: 11, payload: ["item": itemObject(id: "second", order: 2, seq: 11)]))
        try await eventually { model.timeline.count == 2 }
        repo.updateConnectivity(V2NetworkStatus(availability: .offline))
        #expect(model.connection == .offline)
        #expect(model.timeline.count == 2)
        #expect(!model.canSend)
        #expect(model.draft == "Unsent")
        #expect(await model.sendDraft() == nil)
        _ = try await repo.load(sessionId: "session")
        #expect(http.count("snapshot") == 1)
        repo.updateConnectivity(V2NetworkStatus(availability: .online, isExpensive: true, isConstrained: true))
        try await eventually { model.connection == .connected && model.runtime.isFresh }
        #expect(realtime.tickets == 2)
        #expect(realtime.recoveries.last == "seq:11")
        #expect(model.canSend)
        #expect(model.network.isConstrained)
        #expect(http.count("messages") == 0)
    }

    @Test func suspendRetainsObserversAndResumesRecovery() async throws {
        let http = TestHTTPTransport(); let realtime = TestRealtimeAPI()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session"); let task = Task { await model.connect() }
        defer { task.cancel() }
        try await eventually { model.connection == .connected && model.runtime.isFresh }
        repo.suspend()
        #expect(model.connection == .inactive)
        #expect(model.timeline.count == 1)
        let gate = TestGate()
        realtime.ticketGate = gate
        repo.resume()
        #expect(model.connection == .reconnecting)
        gate.release()
        try await eventually { model.connection == .connected }
        #expect(realtime.tickets == 2)
        try await eventually { realtime.recoveries.last == "seq:10" && model.runtime.isFresh }
    }

    @Test func briefBackgroundVisitKeepsTheExistingConnection() async throws {
        let http = TestHTTPTransport(), realtime = TestRealtimeAPI()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session")
        let connection = Task { await model.connect() }
        defer { connection.cancel() }
        try await eventually { model.connection == .connected && model.runtime.isFresh }
        repo.suspend(after: .seconds(15))
        repo.resume()
        #expect(model.connection == .connected)
        #expect(model.runtime.isFresh)
        #expect(realtime.tickets == 1)
    }

    @Test func backgroundGraceExpirationSuspendsUntilForeground() async throws {
        let repo = repository(transport: TestHTTPTransport())
        defer { repo.reset() }
        let model = repo.session(id: "session")
        let connection = Task { await model.connect() }
        defer { connection.cancel() }
        try await eventually { model.connection == .connected }
        repo.suspend(after: .milliseconds(1))
        try await eventually { model.connection == .inactive }
        repo.resume()
        try await eventually { model.connection == .connected && model.runtime.isFresh }
    }

    @Test func foregroundAfterMissedBackgroundDeadlineRestartsRecovery() async throws {
        var clock = Date()
        let repo = repository(transport: TestHTTPTransport(), now: { clock })
        defer { repo.reset() }
        let model = repo.session(id: "session")
        let connection = Task { await model.connect() }
        defer { connection.cancel() }
        try await eventually { model.connection == .connected }
        repo.suspend(after: .seconds(15))
        clock = clock.addingTimeInterval(20)
        repo.resume()
        #expect(model.connection == .reconnecting)
        try await eventually { model.connection == .connected && model.runtime.isFresh }
    }

    @Test func recoverableSocketLossUsesReconnectStatusWithoutShowingFailure() async throws {
        let http = TestHTTPTransport(); let realtime = TestRealtimeAPI()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session"); let task = Task { await model.connect() }
        defer { task.cancel() }
        try await eventually { model.connection == .connected && model.runtime.isFresh }

        let gate = TestGate()
        realtime.ticketGate = gate
        realtime.failLast(URLError(.networkConnectionLost))
        try await eventually { model.connection == .reconnecting }

        #expect(model.failure == nil)
        gate.release()
        try await eventually { model.connection == .connected && model.runtime.isFresh }
        #expect(realtime.tickets == 2)
        #expect(model.failure == nil)
    }

    @Test func unrecoverableSocketFailureRemainsVisible() async throws {
        let http = TestHTTPTransport(); let realtime = TestRealtimeAPI()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session"); let task = Task { await model.connect() }
        defer { task.cancel() }
        try await eventually { model.connection == .connected && model.runtime.isFresh }

        realtime.failLast(HTTPError.unauthorized)
        try await eventually { model.failure?.kind == .authentication }

        if case .failed = model.connection {} else {
            Issue.record("Unrecoverable socket failure must stop reconnecting")
        }
        #expect(realtime.tickets == 1)
    }

    @Test func resetRejectsLateResponsesAndClearsRetainedObjects() async throws {
        let http = TestHTTPTransport(); let gate = TestGate()
        http.respond = { call in await gate.wait(); return try http.defaultResponse(call) }
        let repo = repository(transport: http)
        let model = repo.session(id: "session"); model.draft = "Private draft"
        let load = Task { try await repo.load(sessionId: "session") }
        try await eventually { http.count("snapshot") == 1 }
        repo.reset(); gate.release()
        if case .success = await load.result { Issue.record("Old account request populated a reset cache") }
        #expect(repo.cachedSessionIDs.isEmpty)
        #expect(!model.isValid)
        #expect(model.draft.isEmpty)
        #expect(model.metadata == nil)
    }

    @Test func lruEvictsInactiveSessionsButProtectsLocalWork() throws {
        let repo = repository(transport: TestHTTPTransport(), policy: V2SessionCachePolicy(maximumSessions: 2))
        defer { repo.reset() }
        let one = repo.session(id: "one"); one.draft = "Keep me"
        let two = repo.session(id: "two")
        _ = repo.session(id: "three")
        #expect(repo.cachedSessionIDs == ["one", "three"])
        #expect(one.isValid)
        #expect(!two.isValid)
    }

    @Test func catalogReadsCoalesceExpireAndInvalidateOnNetworkLoss() async throws {
        let http = TestHTTPTransport(); var date = Date()
        let repo = repository(transport: http, now: { date })
        defer { repo.reset() }
        async let one = repo.catalogs(sessionId: "session")
        async let two = repo.catalogs(sessionId: "session")
        _ = try await (one, two)
        #expect(http.count("catalogs/model") == 1)
        _ = try await repo.catalogs(sessionId: "session")
        #expect(http.count("catalogs/model") == 1)
        date += 31
        _ = try await repo.catalogs(sessionId: "session")
        #expect(http.count("catalogs/model") == 2)
        repo.updateConnectivity(V2NetworkStatus(availability: .offline))
        do { _ = try await repo.catalogs(sessionId: "session"); Issue.record("Offline catalog was considered fresh") }
        catch { #expect((error as? V2ClientFailure)?.kind == .offline) }
        repo.updateConnectivity(V2NetworkStatus(availability: .online))
        _ = try await repo.catalogs(sessionId: "session")
        #expect(http.count("catalogs/model") == 3)
    }

    @Test func snapshotRequiredMayRewindCursorAndThenRefreshLiveFacts() async throws {
        let http = TestHTTPTransport(); let realtime = TestRealtimeAPI()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session"); let task = Task { await model.connect() }
        defer { task.cancel() }
        try await eventually { model.connection == .connected && model.runtime.isFresh }
        realtime.yield(try event("vendor.updated", seq: 11))
        try await eventually { repo.cached(sessionId: "session")?.cursor == "seq:11" }
        realtime.onRecover = { V2EventRecoveryResponse(events: [], nextCursor: "seq:4", snapshotRequired: true, serverTime: "") }
        http.respond = { call in
            if call.path.hasSuffix("snapshot") {
                var object = try fixtureObject("snapshot"); object["eventCursor"] = "seq:4"
                return try JSONSerialization.data(withJSONObject: object)
            }
            return try http.defaultResponse(call)
        }
        realtime.yield(try event("session.refetch_required", seq: 12))
        try await eventually { repo.cached(sessionId: "session")?.cursor == "seq:4" }
        try await eventually { model.runtime.isFresh }
        #expect(http.count("snapshot") == 2)
    }

    @Test func cachedOpenDuringRequiredSnapshotDoesNotPoisonRecoveryTask() async throws {
        let http = TestHTTPTransport(), realtime = TestRealtimeAPI(), gate = TestGate()
        let repo = repository(transport: http, realtime: realtime)
        defer { gate.release(); repo.reset() }
        _ = try await repo.load(sessionId: "session")
        var snapshotRequests = 0
        http.respond = { call in
            if call.path.hasSuffix("snapshot") {
                snapshotRequests += 1
                if snapshotRequests == 1 { await gate.wait() }
                var object = try fixtureObject("snapshot")
                object["eventCursor"] = "seq:20"
                return try JSONSerialization.data(withJSONObject: object)
            }
            return try http.defaultResponse(call)
        }
        realtime.onRecover = {
            V2EventRecoveryResponse(events: [], nextCursor: "seq:20",
                snapshotRequired: realtime.recoveries.last != "seq:20", serverTime: "")
        }
        let model = repo.session(id: "session")
        let connection = Task { await model.connect() }
        defer { connection.cancel() }
        try await eventually { snapshotRequests == 1 }
        // Opening the already-cached view advances readVersion while recovery
        // is still fetching the mandatory replacement snapshot.
        _ = try await repo.open(sessionId: "session")
        gate.release()
        try await eventually { snapshotRequests >= 2 && model.runtime.isFresh }
        #expect(repo.cached(sessionId: "session")?.cursor == "seq:20")
        #expect(model.connection == .connected)
    }

    @Test func pendingSendTimeoutKeepsDraftAndDoesNotReplayThenEchoConfirms() async throws {
        let http = TestHTTPTransport(); let realtime = TestRealtimeAPI()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session"); let task = Task { await model.connect() }
        defer { task.cancel() }
        try await eventually { model.canSend }
        http.respond = { call in
            if call.path.hasSuffix("messages") { throw URLError(.timedOut) }
            return try http.defaultResponse(call)
        }
        model.draft = "Hello again"
        let pending = try #require(await model.sendDraft())
        if case .uncertain = pending.delivery {} else { Issue.record("Timeout must leave delivery uncertain") }
        #expect(model.draft == "Hello again")
        #expect(await model.sendDraft() == nil)
        #expect(http.count("messages") == 1)
        realtime.yield(try event("timeline.item_created", seq: 11, payload: ["item": itemObject(id: "echo", order: 2, seq: 11, clientID: pending.id)]))
        try await eventually { pending.delivery == .confirmed }
        #expect(model.draft.isEmpty)
        #expect(model.pendingMessages.isEmpty)
        #expect(http.count("snapshot") == 1)
    }

    @Test func echoBeforeHTTPFailureWinsAndConcurrentDraftEditsSurvive() async throws {
        let http = TestHTTPTransport(); let realtime = TestRealtimeAPI(); let gate = TestGate()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session"); let connection = Task { await model.connect() }
        defer { connection.cancel() }
        try await eventually { model.canSend }
        http.respond = { call in
            if call.path.hasSuffix("messages") { await gate.wait(); throw URLError(.networkConnectionLost) }
            return try http.defaultResponse(call)
        }
        model.draft = "First"
        let send = Task { await model.sendDraft() }
        try await eventually { http.count("messages") == 1 }
        let pending = try #require(model.pendingMessages.first)
        model.draft = "Next thought"
        realtime.yield(try event("timeline.item_created", seq: 11, payload: ["item": itemObject(id: "echo", order: 2, seq: 11, clientID: pending.id)]))
        try await eventually { pending.delivery == .confirmed }
        gate.release(); _ = await send.value
        #expect(pending.delivery == .confirmed)
        #expect(model.draft == "Next thought")
    }

    @Test func transientLiveReadFailureKeepsSocketAndRetriesWithoutEnablingControls() async throws {
        let http = TestHTTPTransport(), realtime = TestRealtimeAPI(), gate = TestGate()
        var failState = true
        http.respond = { call in
            if call.path.hasSuffix("/state") {
                if failState { throw HTTPError.server(statusCode: 503, message: "Runtime unavailable") }
                await gate.wait()
            }
            return try http.defaultResponse(call)
        }
        let repo = repository(transport: http, realtime: realtime)
        defer { gate.release(); repo.reset() }
        let model = repo.session(id: "session")
        let task = Task { await model.connect() }
        defer { task.cancel() }
        try await eventually { model.failure?.message == "Runtime unavailable" }
        #expect(model.connection == .connected)
        #expect(!model.canSend)
        #expect(!model.runtime.isFresh)
        failState = false
        realtime.yield(try event("timeline.item_created", seq: 11,
            payload: ["item": itemObject(id: "during-retry", order: 2, seq: 11)]))
        try await eventually { model.timeline.count == 2 && http.count("state") >= 2 }
        #expect(realtime.tickets == 1)
        gate.release()
        try await eventually { model.runtime.isFresh && model.canSend }
        #expect(model.failure == nil)
        #expect(realtime.tickets == 1)
    }

    @Test func liveRecoveryAuthenticationFailureStopsWithoutOpeningAnotherSocket() async throws {
        let http = TestHTTPTransport(), realtime = TestRealtimeAPI()
        var reads = 0
        http.respond = { call in
            if call.path.hasSuffix("/state") {
                reads += 1
                if reads == 1 { throw HTTPError.server(statusCode: 503, message: "Retry") }
                throw HTTPError.server(statusCode: 401, message: "Expired")
            }
            return try http.defaultResponse(call)
        }
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session")
        let task = Task { await model.connect() }
        defer { task.cancel() }
        try await eventually { model.connection == .failed("Expired") }
        #expect(!model.canSend)
        #expect(realtime.tickets == 1)
    }

    @Test func liveReadFailureNeverEnablesControlsAndAuthFailureStopsReconnect() async throws {
        let http = TestHTTPTransport(); let realtime = TestRealtimeAPI()
        http.respond = { call in
            if call.path.hasSuffix("/state") { throw HTTPError.server(statusCode: 401, message: "Expired") }
            return try http.defaultResponse(call)
        }
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session"); let task = Task { await model.connect() }
        defer { task.cancel() }
        try await eventually { model.failure?.kind == .authentication }
        #expect(!model.canSend)
        #expect(model.timeline.count == 1)
        #expect(realtime.tickets == 1)
        #expect(model.connection == .failed("Expired"))
    }

    @Test func catalogInvalidationRejectsLateInflightResponse() async throws {
        let http = TestHTTPTransport(); let gate = TestGate()
        http.respond = { call in await gate.wait(); return try http.defaultResponse(call) }
        let repo = repository(transport: http)
        defer { repo.reset() }
        let old = Task { try await repo.catalogs(sessionId: "session") }
        try await eventually { http.count("catalogs/model") == 1 }
        repo.updateConnectivity(V2NetworkStatus(availability: .offline))
        gate.release()
        if case .success = await old.result { Issue.record("An invalidated catalog read succeeded") }
        repo.updateConnectivity(V2NetworkStatus(availability: .online))
        _ = try await repo.catalogs(sessionId: "session")
        #expect(http.count("catalogs/model") == 2)
    }

    @Test func metadataBufferedBeforeLiveReadStillApplies() async throws {
        let http = TestHTTPTransport(); let realtime = TestRealtimeAPI(); let gate = TestGate()
        realtime.onRecover = {
            await gate.wait()
            return V2EventRecoveryResponse(events: [], nextCursor: "seq:10", snapshotRequired: false, serverTime: "")
        }
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session"); let task = Task { await model.connect() }
        defer { task.cancel() }
        try await eventually { realtime.recoveries.count == 1 }
        var meta = try fixtureObject("session")["session"] as! [String: Any]
        meta["title"] = "Renamed during recovery"
        realtime.yield(try event("session.meta.updated", payload: ["session": meta]))
        gate.release()
        try await eventually { model.metadata?.title == "Renamed during recovery" }
        #expect(model.canSend)
    }

    @Test func historyRequestCannotOverwriteANewerTimelineReset() async throws {
        let http = TestHTTPTransport(); let realtime = TestRealtimeAPI(); let gate = TestGate()
        http.respond = { call in
            if call.path.hasSuffix("snapshot") {
                var value = try fixtureObject("snapshot")
                var timeline = value["timeline"] as! [String: Any]; timeline["hasMore"] = true; value["timeline"] = timeline
                return try JSONSerialization.data(withJSONObject: value)
            }
            if call.path.hasSuffix("timeline") { await gate.wait() }
            return try http.defaultResponse(call)
        }
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session"); let task = Task { await model.connect() }
        defer { task.cancel() }
        try await eventually { model.canSend }
        let history = Task { try await repo.loadOlder(sessionId: "session") }
        try await eventually { http.count("timeline") == 1 }
        realtime.yield(try event("timeline.snapshot", seq: 11, payload: ["items": []]))
        try await eventually { model.timeline.isEmpty }
        gate.release()
        if case .success = await history.result { Issue.record("An older history page survived timeline reset") }
        #expect(model.timeline.isEmpty)
        #expect(repo.cached(sessionId: "session")?.cursor == "seq:11")
    }

    @Test func rejectedRuntimeActionDoesNotLookLikeSuccessfulSend() async throws {
        let http = TestHTTPTransport()
        http.respond = { _ in try fixtureData("rpcError") }
        let repo = repository(transport: http)
        defer { repo.reset() }
        do {
            _ = try await repo.send(sessionId: "session", content: "Hello", clientMessageID: "client")
            Issue.record("RPC ok:false was ignored")
        } catch { #expect((error as? V2RuntimeError)?.code == "notice_not_found") }
        #expect(http.count("messages") == 1)
        #expect(http.count("snapshot") == 0)
    }

    @Test func confirmedTakeoverSurvivesAFailedFollowupReadWithoutReplaying() async throws {
        let http = TestHTTPTransport(); let realtime = TestRealtimeAPI()
        let repo = repository(transport: http, realtime: realtime)
        defer { repo.reset() }
        let model = repo.session(id: "session"); let task = Task { await model.connect() }
        defer { task.cancel() }
        try await eventually { model.canSend }
        http.respond = { call in
            if call.path.hasSuffix("/state") { throw URLError(.networkConnectionLost) }
            return try http.defaultResponse(call)
        }
        try await repo.setTakeover(sessionId: "session", enabled: true)
        #expect(model.metadata?.takeover == true)
        #expect(!model.runtime.isFresh && !model.canSend)
        #expect(model.failure != nil && http.count("takeover") == 1)
    }
}
