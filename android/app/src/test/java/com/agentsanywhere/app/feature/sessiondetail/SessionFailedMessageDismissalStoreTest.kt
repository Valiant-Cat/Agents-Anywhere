package com.agentsanywhere.app.feature.sessiondetail

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28], manifest = Config.NONE)
class SessionFailedMessageDismissalStoreTest {
    @Test
    fun dismissalsPersistPerScopeAndCanBeRemovedOrMoved() {
        val context = RuntimeEnvironment.getApplication()
        val store = SharedPreferencesSessionFailedMessageDismissalStore(context)

        store.add("scope-a", "session-a", setOf("message-a", "client-a"))
        store.add("scope-b", "session-a", setOf("other-scope"))
        store.remove("scope-a", "session-a", setOf("client-a"))
        store.move("scope-a", "session-a", "session-b")

        val reopened = SharedPreferencesSessionFailedMessageDismissalStore(context)
        assertEquals(setOf("message-a"), reopened.read("scope-a", "session-b"))
        assertTrue(reopened.read("scope-a", "session-a").isEmpty())
        assertEquals(setOf("other-scope"), reopened.read("scope-b", "session-a"))
    }
}
