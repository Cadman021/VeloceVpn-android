package com.cadman.veloce

import java.util.concurrent.atomic.AtomicLong

/**
 * Thread-safe source of truth for the tunnel's session identity and phase.
 *
 * The service, the Quick Settings tile and the Flutter MethodChannel can all
 * ask for a transition at the same time. Keeping the decision in one
 * synchronized object means a late start result can never overwrite the
 * session that replaced it, and a stale stop can never tear down a newer
 * tunnel.
 *
 * This class deliberately has no Android dependencies so the transition rules
 * can be exercised by local JVM unit tests.
 */
class VpnSessionLifecycle {
    private val lock = Any()
    private val generationCounter = AtomicLong(0L)

    @Volatile
    var activeSessionId: String? = null
        private set

    @Volatile
    var activeConfigId: String? = null
        private set

    @Volatile
    var isStarting: Boolean = false
        private set

    @Volatile
    var isRunning: Boolean = false
        private set

    @Volatile
    var isReconnecting: Boolean = false
        private set

    @Volatile
    var isStopping: Boolean = false
        private set

    @Volatile
    var requestGeneration: Long = 0L
        private set

    @Volatile
    var lastError: String? = null
        private set

    @Volatile
    var lastRejectedSessionId: String? = null
        private set

    @Volatile
    var lastRejectedReason: String? = null
        private set

    val generation: Long
        get() = requestGeneration

    val isIdle: Boolean
        get() = !isStarting && !isRunning && !isReconnecting && !isStopping

    /**
     * Claims a start request. Returns the generation that owns the attempt,
     * or null when another transition already owns the service.
     */
    fun beginStart(
        sessionId: String,
        configId: String,
    ): Long? =
        synchronized(lock) {
            if (isStopping) {
                reject(sessionId, "stop_in_progress")
                return@synchronized null
            }
            if (isStarting) {
                reject(sessionId, "start_in_progress")
                return@synchronized null
            }

            activeSessionId = sessionId
            activeConfigId = configId
            isStarting = true
            isRunning = false
            isReconnecting = false
            isStopping = false
            lastError = null
            requestGeneration = generationCounter.incrementAndGet()
            requestGeneration
        }

    /** Records a start that could not even be attempted (for example missing config). */
    fun rejectStart(
        sessionId: String,
        reason: String,
        error: String? = null,
    ) {
        synchronized(lock) {
            reject(sessionId, reason)
            if (error != null) lastError = error
        }
    }

    /** Commits a successful start only if it still owns the active generation. */
    fun markRunning(
        sessionId: String,
        configId: String,
        generation: Long,
    ): Boolean =
        synchronized(lock) {
            if (generation <= 0L || generation != requestGeneration) return@synchronized false
            if (!isStarting) return@synchronized false
            if (sessionId != activeSessionId || configId != activeConfigId) {
                return@synchronized false
            }

            isStarting = false
            isRunning = true
            isReconnecting = false
            isStopping = false
            lastError = null
            true
        }

    /** Releases the starting flag for the owning attempt without changing a newer state. */
    fun finishStart(generation: Long) {
        synchronized(lock) {
            if (generation == requestGeneration) isStarting = false
        }
    }

    /**
     * Records a start failure. Returns false when the attempt was superseded,
     * so the caller does not tear down a newer tunnel.
     */
    fun failStart(
        generation: Long,
        message: String,
    ): Boolean =
        synchronized(lock) {
            if (generation <= 0L || generation != requestGeneration) return@synchronized false
            if (!isStarting) return@synchronized false

            isStarting = false
            isRunning = false
            isStopping = false
            lastError = message
            // Invalidate this attempt so a duplicate failure cannot run cleanup twice.
            requestGeneration = generationCounter.incrementAndGet()
            true
        }

    /**
     * Starts a stop. The running flag intentionally stays true until
     * [markStopped], so the UI keeps showing the tunnel while cleanup runs.
     */
    fun beginStop(targetSessionId: String? = null): Long? =
        synchronized(lock) {
            if (targetSessionId != null && targetSessionId != activeSessionId) {
                return@synchronized null
            }

            isStopping = true
            isStarting = false
            isReconnecting = false
            requestGeneration = generationCounter.incrementAndGet()
            requestGeneration
        }

    /** Cancels only a start that still belongs to [targetSessionId]. */
    fun cancelStart(targetSessionId: String? = null): Boolean =
        synchronized(lock) {
            if (!isStarting) return@synchronized false
            if (targetSessionId != null && targetSessionId != activeSessionId) {
                return@synchronized false
            }

            isStarting = false
            isRunning = false
            isStopping = true
            isReconnecting = false
            requestGeneration = generationCounter.incrementAndGet()
            true
        }

    /** Marks a live tunnel as waiting for a reconnect without dropping its identity. */
    fun scheduleReconnect() {
        synchronized(lock) {
            if (isStopping || activeSessionId == null) return
            if (isReconnecting) {
                isRunning = false
                isStarting = false
                return
            }

            isRunning = false
            isStarting = false
            isReconnecting = true
            lastError = null
            requestGeneration = generationCounter.incrementAndGet()
        }
    }

    /** Claims the next reconnect attempt while keeping [isReconnecting] true until it succeeds. */
    fun beginReconnect(): Long? =
        synchronized(lock) {
            if (!isReconnecting || isStopping || activeSessionId == null) {
                return@synchronized null
            }

            isStarting = true
            isRunning = false
            lastError = null
            requestGeneration = generationCounter.incrementAndGet()
            requestGeneration
        }

    /** Exhausted all reconnect attempts: leave diagnostics and become idle. */
    fun failReconnect() {
        synchronized(lock) {
            isStarting = false
            isRunning = false
            isReconnecting = false
            isStopping = false
            lastError = "reconnect_failed"
            requestGeneration = generationCounter.incrementAndGet()
        }
    }

    /** Final cleanup for the session that was stopped. Identity and errors stay for diagnostics. */
    fun markStopped() {
        synchronized(lock) {
            isStarting = false
            isRunning = false
            isReconnecting = false
            isStopping = false
        }
    }

    /** Credential-free snapshot consumed by Flutter and diagnostics. */
    fun snapshot(): Map<String, Any> =
        synchronized(lock) {
            mapOf(
                "sessionId" to (activeSessionId ?: ""),
                "configId" to (activeConfigId ?: ""),
                "running" to isRunning,
                "starting" to isStarting,
                "reconnecting" to isReconnecting,
                "stopping" to isStopping,
                "requestGeneration" to requestGeneration,
                "lastError" to (lastError ?: ""),
                "lastRejectedSessionId" to (lastRejectedSessionId ?: ""),
                "lastRejectedReason" to (lastRejectedReason ?: ""),
            )
        }

    private fun reject(
        sessionId: String,
        reason: String,
    ) {
        lastRejectedSessionId = sessionId
        lastRejectedReason = reason
    }
}
