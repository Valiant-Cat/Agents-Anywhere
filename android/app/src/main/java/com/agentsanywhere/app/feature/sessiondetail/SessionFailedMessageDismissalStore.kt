package com.agentsanywhere.app.feature.sessiondetail

import android.content.Context
import java.security.MessageDigest

/** Persists failed user messages the current account chose to hide on this device. */
interface SessionFailedMessageDismissalStore {
    fun read(scope: String, sessionId: String): Set<String>

    fun add(scope: String, sessionId: String, messageIds: Set<String>)

    fun remove(scope: String, sessionId: String, messageIds: Set<String>)

    fun move(scope: String, fromSessionId: String, toSessionId: String)
}

internal class InMemorySessionFailedMessageDismissalStore : SessionFailedMessageDismissalStore {
    private val lock = Any()
    private val dismissed = mutableMapOf<String, MutableSet<String>>()

    override fun read(scope: String, sessionId: String): Set<String> = synchronized(lock) {
        dismissed[key(scope, sessionId)].orEmpty().toSet()
    }

    override fun add(scope: String, sessionId: String, messageIds: Set<String>) {
        val ids = messageIds.filter(String::isNotBlank).toSet()
        if (ids.isEmpty()) return
        synchronized(lock) {
            dismissed.getOrPut(key(scope, sessionId)) { mutableSetOf() }.addAll(ids)
        }
    }

    override fun remove(scope: String, sessionId: String, messageIds: Set<String>) {
        if (messageIds.isEmpty()) return
        synchronized(lock) {
            val storageKey = key(scope, sessionId)
            val remaining = dismissed[storageKey] ?: return
            remaining.removeAll(messageIds)
            if (remaining.isEmpty()) dismissed.remove(storageKey)
        }
    }

    override fun move(scope: String, fromSessionId: String, toSessionId: String) {
        if (fromSessionId == toSessionId) return
        synchronized(lock) {
            val sourceKey = key(scope, fromSessionId)
            val ids = dismissed.remove(sourceKey) ?: return
            if (ids.isEmpty()) return
            dismissed.getOrPut(key(scope, toSessionId)) { mutableSetOf() }.addAll(ids)
        }
    }

    private fun key(scope: String, sessionId: String): String = "$scope\u0000$sessionId"
}

internal class SharedPreferencesSessionFailedMessageDismissalStore(
    context: Context,
) : SessionFailedMessageDismissalStore {
    private val preferences = context.applicationContext.getSharedPreferences(
        "agents_anywhere_failed_message_dismissals",
        Context.MODE_PRIVATE,
    )
    private val lock = Any()

    override fun read(scope: String, sessionId: String): Set<String> = synchronized(lock) {
        preferences.getStringSet(key(scope, sessionId), emptySet()).orEmpty().toSet()
    }

    override fun add(scope: String, sessionId: String, messageIds: Set<String>) {
        val ids = messageIds.filter(String::isNotBlank).toSet()
        if (ids.isEmpty()) return
        synchronized(lock) {
            val storageKey = key(scope, sessionId)
            val next = preferences.getStringSet(storageKey, emptySet()).orEmpty().toMutableSet()
            next.addAll(ids)
            preferences.edit().putStringSet(storageKey, next).apply()
        }
    }

    override fun remove(scope: String, sessionId: String, messageIds: Set<String>) {
        if (messageIds.isEmpty()) return
        synchronized(lock) {
            val storageKey = key(scope, sessionId)
            val next = preferences.getStringSet(storageKey, emptySet()).orEmpty().toMutableSet()
            next.removeAll(messageIds)
            val editor = preferences.edit()
            if (next.isEmpty()) editor.remove(storageKey) else editor.putStringSet(storageKey, next)
            editor.apply()
        }
    }

    override fun move(scope: String, fromSessionId: String, toSessionId: String) {
        if (fromSessionId == toSessionId) return
        synchronized(lock) {
            val sourceKey = key(scope, fromSessionId)
            val ids = preferences.getStringSet(sourceKey, emptySet()).orEmpty()
            if (ids.isEmpty()) return
            val targetKey = key(scope, toSessionId)
            val target = preferences.getStringSet(targetKey, emptySet()).orEmpty().toMutableSet()
            target.addAll(ids)
            preferences.edit()
                .remove(sourceKey)
                .putStringSet(targetKey, target)
                .apply()
        }
    }

    private fun key(scope: String, sessionId: String): String {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest("$scope\u0000$sessionId".toByteArray(Charsets.UTF_8))
        return "session_" + digest.joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }
}
