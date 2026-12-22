package com.agentsanywhere.app.feature.sessiondetail

import com.agentsanywhere.app.api.RemoteSessionEventEnvelope
import com.agentsanywhere.app.api.RemoteSessionEventPayload
import com.agentsanywhere.app.api.RemoteTimelineItem
import com.agentsanywhere.app.api.SessionsApi
import com.agentsanywhere.app.feature.auth.AuthSessionReader
import com.agentsanywhere.app.feature.sessions.toAgentSession
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class FailedSendDiscardTest {
    @Test
    fun deletingAFailedSendRemovesItFromTheVisitAndFromLaterVisits() = withServer { controller ->
        val failed = failedSend(controller)
        assertTrue(failed.messages.single { it.id == FAILED_ID }.isFailedLocalSend)

        val deleted = controller.discardFailedMessage(SESSION_ID, failed, FAILED_ID)

        assertEquals(listOf("server"), deleted.messages.map { it.id })
        // The next visit starts from these stored messages.
        assertTrue(controller.optimisticMessages(SESSION_ID).isEmpty())
    }

    @Test
    fun aSnapshotRequestedBeforeTheDeletionCannotBringTheMessageBack() = withServer { controller ->
        val requestState = failedSend(controller)
        val deleted = controller.discardFailedMessage(SESSION_ID, requestState, FAILED_ID)

        val snapshot = runBlocking { controller.loadInitialSnapshot(SESSION_ID, emptyList(), requestState) }.getOrThrow()
        assertFalse(snapshot.messages.any { it.id == FAILED_ID })

        val merged = controller.mergeSnapshotWithLiveState(SESSION_ID, snapshot, deleted, requestState)
        assertFalse(merged.messages.any { it.id == FAILED_ID })
        assertTrue(controller.optimisticMessages(SESSION_ID).isEmpty())
    }

    @Test
    fun sendingTheSameMessageAgainShowsItAgain() = withServer { controller ->
        val deleted = controller.discardFailedMessage(SESSION_ID, failedSend(controller), FAILED_ID)

        val resent = controller.addOptimisticMessage(SESSION_ID, deleted, "hello", FAILED_ID)

        assertEquals("pending", resent.messages.single { it.id == FAILED_ID }.status)
        assertEquals(listOf(FAILED_ID), controller.optimisticMessages(SESSION_ID).map { it.id })
    }

    @Test
    fun onlyFailedUserMessagesCanBeDeleted() = withServer { controller ->
        val sending = controller.addOptimisticMessage(SESSION_ID, loaded(), "hello", FAILED_ID)
        val accepted = loaded().copy(
            timeline = SessionTimelineState(
                messages = listOf(
                    TimelineMessage(
                        id = "accepted",
                        author = MessageAuthor.User,
                        text = "hello",
                        status = "done",
                        orderSeq = 2,
                    ),
                ),
            ),
        )
        val failedAgent = loaded().copy(
            timeline = SessionTimelineState(
                messages = listOf(
                    TimelineMessage(
                        id = "agent-error",
                        author = MessageAuthor.Agent,
                        text = "failed",
                        status = "failed",
                        orderSeq = 2,
                    ),
                ),
            ),
        )

        assertSame(sending, controller.discardFailedMessage(SESSION_ID, sending, FAILED_ID))
        assertSame(accepted, controller.discardFailedMessage(SESSION_ID, accepted, "accepted"))
        assertSame(failedAgent, controller.discardFailedMessage(SESSION_ID, failedAgent, "agent-error"))
        assertEquals(listOf(FAILED_ID), controller.optimisticMessages(SESSION_ID).map { it.id })
    }

    @Test
    fun theServerEchoOfADeletedSendStillAppears() = withServer { controller ->
        val deleted = controller.discardFailedMessage(SESSION_ID, failedSend(controller), FAILED_ID)
        val echo = TimelineMessage(
            id = "echo",
            author = MessageAuthor.User,
            text = "hello",
            orderSeq = 2,
            clientMessageId = FAILED_ID,
        )

        val next = controller.applyOlder(
            SESSION_ID,
            deleted,
            SessionTimelineState(messages = listOf(echo)),
            deleted.timeline.historyGeneration,
        )

        assertEquals(setOf("server", "echo"), next.messages.map { it.id }.toSet())
    }

    @Test
    fun aFailedServerEchoOfADeletedSendStaysHidden() = withServer { controller ->
        val deleted = controller.discardFailedMessage(SESSION_ID, failedSend(controller), FAILED_ID)
        val echo = TimelineMessage(
            id = "echo",
            author = MessageAuthor.User,
            text = "hello",
            status = "failed",
            orderSeq = 2,
            clientMessageId = FAILED_ID,
        )

        val next = controller.applyOlder(
            SESSION_ID,
            deleted,
            SessionTimelineState(messages = listOf(echo)),
            deleted.timeline.historyGeneration,
        )

        assertEquals(listOf("server"), next.messages.map { it.id })
    }

    @Test
    fun deletingAServerFailedUserMessageHidesItAcrossVisitsAndMerges() {
        val dismissals = InMemorySessionFailedMessageDismissalStore()
        val controller = controller(dismissals)
        val original = loaded().copy(
            timeline = SessionTimelineState(
                messages = loaded().messages + serverFailed(),
            ),
        )

        val deleted = controller.discardFailedMessage(SESSION_ID, original, SERVER_FAILED_ID)
        assertEquals(listOf("server"), deleted.messages.map { it.id })

        val reopenedController = controller(dismissals)
        val reopened = reopenedController.mergeSnapshotWithLiveState(
            sessionId = SESSION_ID,
            snapshot = original,
            live = SessionDetailState(),
            requestState = original,
            replaceHistory = true,
        )
        assertEquals(listOf("server"), reopened.messages.map { it.id })

        val older = reopenedController.applyOlder(
            SESSION_ID,
            reopened,
            SessionTimelineState(messages = listOf(serverFailed(orderSeq = 1))),
            reopened.timeline.historyGeneration,
        )
        assertEquals(listOf("server"), older.messages.map { it.id })
    }

    @Test
    fun aRealtimeUpdateCannotBringBackADismissedServerFailure() {
        val dismissals = InMemorySessionFailedMessageDismissalStore()
        val controller = controller(dismissals)
        val original = loaded().copy(
            timeline = SessionTimelineState(
                messages = loaded().messages + serverFailed(),
            ),
        )
        val deleted = controller.discardFailedMessage(SESSION_ID, original, SERVER_FAILED_ID)
        val item = RemoteTimelineItem(
            id = SERVER_FAILED_ID,
            sessionId = SESSION_ID,
            type = "message",
            status = "failed",
            role = "user",
            text = "hello",
            content = JSONObject()
                .put("kind", "text")
                .put("text", "hello")
                .put("error", JSONObject().put("message", "session is running")),
            source = JSONObject()
                .put("runtime", "codex")
                .put("clientMessageId", FAILED_ID),
            orderSeq = 2,
            revision = 2,
            updatedSeq = 11,
            createdAt = "2026-12-22T00:00:00Z",
            updatedAt = "2026-12-22T00:00:00Z",
            contentHash = "failed",
        )
        val event = RemoteSessionEventEnvelope(
            protocolVersion = "1.1",
            eventId = "event-1",
            sequence = 11,
            cursor = "seq:11",
            type = "timeline.item_updated",
            sessionId = SESSION_ID,
            emittedAt = null,
            payload = RemoteSessionEventPayload(item = item),
        )

        val next = controller.applyRealtimeEvent(deleted, event, emptyList())
        assertEquals(listOf("server"), next.messages.map { it.id })
    }

    @Test
    fun resendingAServerFailedMessageShowsTheNewAttempt() {
        val dismissals = InMemorySessionFailedMessageDismissalStore()
        val controller = controller(dismissals)
        val original = loaded().copy(
            timeline = SessionTimelineState(
                messages = loaded().messages + serverFailed(),
            ),
        )
        val deleted = controller.discardFailedMessage(SESSION_ID, original, SERVER_FAILED_ID)

        val resent = controller.addOptimisticMessage(SESSION_ID, deleted, "hello", FAILED_ID)

        assertEquals("pending", resent.messages.single { it.id == FAILED_ID }.status)
        val failedAgain = controller.markOptimisticMessage(
            sessionId = SESSION_ID,
            state = resent,
            clientMessageId = FAILED_ID,
            status = "failed",
            errorMessage = "session is running",
        )
        assertTrue(failedAgain.messages.any { it.id == FAILED_ID })
    }

    @Test
    fun aSuccessfulReplacementRemainsVisibleAfterADismissedFailure() {
        val dismissals = InMemorySessionFailedMessageDismissalStore()
        val controller = controller(dismissals)
        val original = loaded().copy(
            timeline = SessionTimelineState(
                messages = loaded().messages + serverFailed(),
            ),
        )
        val deleted = controller.discardFailedMessage(SESSION_ID, original, SERVER_FAILED_ID)
        val successful = serverFailed(status = "done")

        val next = controller.applyOlder(
            SESSION_ID,
            deleted,
            SessionTimelineState(messages = listOf(successful)),
            deleted.timeline.historyGeneration,
        )

        assertTrue(next.messages.any { it.id == SERVER_FAILED_ID && it.status == "done" })
    }

    @Test
    fun projectionKeepsTheServerFailureReason() {
        val item = RemoteTimelineItem(
            id = SERVER_FAILED_ID,
            sessionId = SESSION_ID,
            type = "message",
            status = "failed",
            role = "user",
            text = "hello",
            content = JSONObject()
                .put("kind", "text")
                .put("text", "hello")
                .put("error", JSONObject().put("message", "session is running")),
            source = JSONObject().put("runtime", "codex").put("clientMessageId", FAILED_ID),
            orderSeq = 2,
            revision = 1,
            updatedSeq = 11,
            createdAt = "2026-12-22T00:00:00Z",
            updatedAt = "2026-12-22T00:00:00Z",
            contentHash = "failed",
        )

        val message = mergeRemoteTimelineItems(
            currentOrdering = emptyList(),
            currentMessages = emptyList(),
            incoming = listOf(item),
            replace = true,
        ).messages.single()

        assertTrue(message.isFailedUserMessage)
        assertEquals("session is running", message.errorMessage)
    }

    @Test
    fun aServerFailedMessageFromSnapshotCanBeDeletedAndDoesNotReturn() = withServer(
        snapshotItems = """[{
            "id":"$SERVER_FAILED_ID",
            "sessionId":"$SESSION_ID",
            "type":"message",
            "status":"failed",
            "role":"user",
            "orderSeq":2,
            "revision":1,
            "updatedSeq":11,
            "contentHash":"failed",
            "createdAt":"2026-12-22T00:00:00Z",
            "updatedAt":"2026-12-22T00:00:00Z",
            "source":{"runtime":"codex","clientMessageId":"$FAILED_ID"},
            "content":{
                "kind":"text",
                "text":"hello",
                "error":{"message":"session is running"}
            }
        }]""",
    ) { controller ->
        val loaded = runBlocking {
            controller.loadInitialSnapshot(SESSION_ID, emptyList())
        }.getOrThrow()
        val failed = loaded.messages.single { it.id == SERVER_FAILED_ID }
        assertTrue(failed.isFailedUserMessage)
        assertEquals("session is running", failed.errorMessage)

        val deleted = controller.discardFailedMessage(SESSION_ID, loaded, failed.id)
        assertTrue(deleted.messages.isEmpty())

        val reloaded = runBlocking {
            controller.loadInitialSnapshot(SESSION_ID, emptyList(), deleted)
        }.getOrThrow()
        assertTrue(reloaded.messages.isEmpty())
    }

    private fun serverFailed(
        status: String = "failed",
        orderSeq: Int = 2,
    ) = TimelineMessage(
        id = SERVER_FAILED_ID,
        author = MessageAuthor.User,
        text = "hello",
        status = status,
        orderSeq = orderSeq,
        clientMessageId = FAILED_ID,
        errorMessage = "session is running",
    )

    private fun controller(
        dismissals: SessionFailedMessageDismissalStore,
    ) = SessionDetailController(
        sessionsApi = SessionsApi(),
        sessionStore = object : AuthSessionReader {
            override fun readServerUrl() = "https://aa.xmfind.cn"
            override fun readAccessToken() = "token"
        },
        failedMessageDismissals = dismissals,
    )

    private fun failedSend(controller: SessionDetailController): SessionDetailState {
        val sending = controller.addOptimisticMessage(SESSION_ID, loaded(), "hello", FAILED_ID)
        return controller.markOptimisticMessage(
            sessionId = SESSION_ID,
            state = sending,
            clientMessageId = FAILED_ID,
            status = "failed",
            errorMessage = "session is running",
        )
    }

    private fun loaded() = SessionDetailState(
        initialized = true,
        meta = SessionMeta(
            session = SessionsApi().parseSession(
                JSONObject().put("id", SESSION_ID).put("connectorId", "connector")
                    .put("runtime", "codex").put("updatedSeq", 10),
            ).toAgentSession(emptyMap()),
        ),
        timeline = SessionTimelineState(
            messages = listOf(TimelineMessage("server", author = MessageAuthor.Agent, text = "ready", orderSeq = 1)),
            nextSeq = 10,
        ),
    )

    private fun withServer(
        snapshotItems: String = "[]",
        block: (SessionDetailController) -> Unit,
    ) {
        val server = MockWebServer()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.requestUrl!!.encodedPath
                return when {
                    path.endsWith("/sessions/$SESSION_ID/snapshot") -> MockResponse()
                        .setHeader("Content-Type", "application/json")
                        .setBody(
                            """{"session":{"id":"$SESSION_ID","connectorId":"connector","runtime":"codex","updatedSeq":10},""" +
                                """"timeline":{"items":$snapshotItems,"nextSeq":10,"hasMore":false},"eventCursor":"seq:10"}""",
                        )
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }
        server.start()
        val controller = SessionDetailController(SessionsApi(), object : AuthSessionReader {
            override fun readServerUrl() = "http://127.0.0.1:${server.port}"
            override fun readAccessToken() = "token"
        })
        try {
            block(controller)
        } finally {
            controller.dispose()
            server.shutdown()
        }
    }

    private companion object {
        const val SESSION_ID = "a"
        const val FAILED_ID = "opt_1"
        const val SERVER_FAILED_ID = "server_failed"
    }
}
