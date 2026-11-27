package com.cadman.veloce

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Collections
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class VpnSessionLifecycleTest {
    @Test
    fun startAndStopTransitionsOwnSession() {
        val state = VpnSessionLifecycle()

        val startGeneration = state.beginStart("session-a", "config-a")!!
        assertTrue(state.isStarting)
        assertFalse(state.isRunning)
        assertTrue(state.markRunning("session-a", "config-a", startGeneration))
        assertTrue(state.isRunning)
        assertFalse(state.isStarting)

        val stopGeneration = state.beginStop("session-a")!!
        assertTrue(state.isStopping)
        assertFalse(state.isStarting)
        assertEquals(startGeneration + 1, stopGeneration)
        // The tunnel is not reported disconnected until the native stop finishes.
        assertTrue(state.isRunning)

        state.markStopped()
        assertTrue(state.isIdle)
        assertFalse(state.isRunning)
        assertEquals("session-a", state.activeSessionId)
        assertEquals("config-a", state.activeConfigId)
    }

    @Test
    fun startWhileStartingIsRejectedWithoutReplacingSession() {
        val state = VpnSessionLifecycle()
        state.beginStart("first", "config-first")

        assertNull(state.beginStart("second", "config-second"))
        assertFalse(state.isRunning)
        assertTrue(state.isStarting)
        assertEquals("first", state.activeSessionId)
        assertEquals("second", state.lastRejectedSessionId)
        assertEquals("start_in_progress", state.lastRejectedReason)
    }

    @Test
    fun startWhileStoppingIsRejected() {
        val state = VpnSessionLifecycle()
        state.beginStart("first", "config-first")
        state.beginStop("first")

        assertNull(state.beginStart("second", "config-second"))
        assertEquals("first", state.activeSessionId)
        assertEquals("stop_in_progress", state.lastRejectedReason)
        assertTrue(state.isStopping)
    }

    @Test
    fun staleStopDoesNotCancelCurrentStart() {
        val state = VpnSessionLifecycle()
        val generation = state.beginStart("current", "config-current")!!

        assertNull(state.beginStop("previous"))
        assertTrue(state.isStarting)
        assertFalse(state.isStopping)
        assertEquals("current", state.activeSessionId)
        assertTrue(state.markRunning("current", "config-current", generation))
    }

    @Test
    fun stopDuringStartInvalidatesLateSuccess() {
        val state = VpnSessionLifecycle()
        val startGeneration = state.beginStart("session-a", "config-a")!!

        val stopGeneration = state.beginStop("session-a")!!
        assertNotEquals(startGeneration, stopGeneration)
        assertFalse(state.markRunning("session-a", "config-a", startGeneration))
        assertFalse(state.isRunning)
        assertTrue(state.isStopping)

        state.finishStart(startGeneration)
        assertTrue(state.isStopping)
        state.markStopped()
        assertTrue(state.isIdle)
    }

    @Test
    fun newStartMayReplaceRunningSessionButOldResultCannotWin() {
        val state = VpnSessionLifecycle()
        val first = state.beginStart("first", "config-first")!!
        assertTrue(state.markRunning("first", "config-first", first))

        val second = state.beginStart("second", "config-second")!!
        assertFalse(state.isRunning)
        assertTrue(state.isStarting)
        assertEquals("second", state.activeSessionId)

        assertFalse(state.markRunning("first", "config-first", first))
        assertFalse(state.isRunning)
        assertTrue(state.markRunning("second", "config-second", second))
        assertTrue(state.isRunning)
    }

    @Test
    fun reconnectKeepsSessionAndOnlyUsesCurrentGeneration() {
        val state = VpnSessionLifecycle()
        val initial = state.beginStart("session-a", "config-a")!!
        assertTrue(state.markRunning("session-a", "config-a", initial))
        val generationBefore = state.generation

        state.scheduleReconnect()
        assertTrue(state.isReconnecting)
        assertFalse(state.isRunning)
        assertEquals("session-a", state.activeSessionId)

        val reconnect = state.beginReconnect()!!
        assertTrue(reconnect > generationBefore)
        assertTrue(state.isStarting)
        assertFalse(state.isRunning)
        assertNull(state.lastError)

        assertFalse(state.markRunning("session-a", "config-a", initial))
        assertTrue(state.markRunning("session-a", "config-a", reconnect))
        assertTrue(state.isRunning)
        assertFalse(state.isReconnecting)
        assertNull(state.beginReconnect())
    }

    @Test
    fun stopCancelsPendingReconnect() {
        val state = VpnSessionLifecycle()
        state.beginStart("session-a", "config-a")
        state.scheduleReconnect()

        val stopGeneration = state.beginStop("session-a")!!
        assertFalse(state.isReconnecting)
        assertTrue(state.isStopping)
        assertNull(state.beginReconnect())
        assertFalse(state.markRunning("session-a", "config-a", stopGeneration - 1))
    }

    @Test
    fun exhaustedReconnectKeepsDiagnosticReason() {
        val state = VpnSessionLifecycle()
        state.beginStart("session-a", "config-a")
        state.scheduleReconnect()

        state.failReconnect()
        assertTrue(state.isIdle)
        assertEquals("reconnect_failed", state.lastError)
        assertEquals("session-a", state.activeSessionId)
    }

    @Test
    fun missingConfigRejectionDoesNotFakeRunning() {
        val state = VpnSessionLifecycle()
        state.rejectStart("bad", "missing_config", "missing_config")

        assertTrue(state.isIdle)
        assertEquals("bad", state.lastRejectedSessionId)
        assertEquals("missing_config", state.lastRejectedReason)
        assertEquals("missing_config", state.lastError)
    }

    @Test
    fun concurrentTileAndFlutterStartsCreateExactlyOneSession() {
        val attempts = 24
        val state = VpnSessionLifecycle()
        val ready = CountDownLatch(attempts)
        val go = CountDownLatch(1)
        val accepted = Collections.synchronizedList(mutableListOf<Pair<String, Long>>())
        val rejected = Collections.synchronizedList(mutableListOf<String>())
        val executor = Executors.newFixedThreadPool(attempts)
        try {
            repeat(attempts) { index ->
                executor.execute {
                    ready.countDown()
                    go.await()
                    val sessionId = "session-$index"
                    val generation = state.beginStart(sessionId, "config-$index")
                    if (generation == null) {
                        rejected.add(sessionId)
                    } else {
                        accepted.add(sessionId to generation)
                    }
                }
            }
            assertTrue(ready.await(5, TimeUnit.SECONDS))
            go.countDown()
            executor.shutdown()
            assertTrue(executor.awaitTermination(5, TimeUnit.SECONDS))
        } finally {
            executor.shutdownNow()
        }

        assertEquals(1, accepted.size)
        assertEquals(attempts - 1, rejected.size)
        assertEquals(accepted.single().first, state.activeSessionId)
        assertTrue(state.isStarting)
        assertFalse(state.isRunning)
        assertEquals("start_in_progress", state.lastRejectedReason)
        assertEquals(1L, state.snapshot()["requestGeneration"] as Long)
    }
}
