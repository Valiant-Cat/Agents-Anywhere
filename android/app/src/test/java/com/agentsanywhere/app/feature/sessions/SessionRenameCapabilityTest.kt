package com.agentsanywhere.app.feature.sessions

import com.agentsanywhere.app.model.AgentSession
import com.agentsanywhere.app.model.SessionStatus
import org.junit.Assert.assertEquals
import org.junit.Test

class SessionRenameCapabilityTest {
    private fun session(canRename: Boolean?, updatedSeq: Int) = AgentSession(
        id = "session",
        connectorId = "device",
        projectId = null,
        deviceName = "Laptop",
        title = "Task",
        summary = "",
        cwd = null,
        workspaceLabel = "",
        runtime = "codex",
        runtimeLabel = "Codex",
        status = SessionStatus.Idle,
        statusLabel = "",
        updatedAtLabel = "",
        metaLabel = "",
        pinned = false,
        archived = false,
        unread = false,
        lastReadSeq = 0,
        takeover = false,
        connectorOnline = true,
        live = false,
        sortKey = "",
        updatedSeq = updatedSeq,
        canRename = canRename,
    )

    @Test
    fun authoritativeMetadataDisablesRenameWhenCapabilityDisappears() {
        val current = session(canRename = true, updatedSeq = 1)
        val incoming = session(canRename = false, updatedSeq = 2)

        assertEquals(false, mergeAuthoritativeSessionMetadata(current, incoming).canRename)
    }

    @Test
    fun missingRenameCapabilityKeepsTheLastKnownValue() {
        val current = session(canRename = true, updatedSeq = 1)
        val incoming = session(canRename = null, updatedSeq = 2)

        assertEquals(true, mergeAuthoritativeSessionMetadata(current, incoming).canRename)
    }
}
