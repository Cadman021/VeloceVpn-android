package com.cadman.veloce

import org.json.JSONObject

/**
 * Parses the traffic-counter payloads Xray can expose on its loopback metrics
 * listener, and owns the source codes reported to Flutter.
 *
 * libXray builds register Xray's `stats` handler and the Prometheus handler
 * behind different feature flags. On the shipped build `/debug/vars` answers
 * with the Go expvar JSON dump (including `stats`) while `/metrics` returns
 * 404, so both formats must be understood.
 *
 * Kept free of Android types so it can be unit tested on the JVM.
 */
internal object TunnelStats {
    /** No tunnel counter is available; the UI must not show a speed. */
    const val SOURCE_NONE = 0L

    /** Counters came from Xray's own tunnel statistics. */
    const val SOURCE_TUNNEL = 1L

    /**
     * Sums every inbound counter from an expvar dump shaped like
     * `{"stats":{"inbound":{"tun-in":{"downlink":N,"uplink":M}}}}`.
     *
     * Only inbound counters are summed: outbound counters count the same
     * bytes again, and adding both would double the reported speed.
     */
    fun parseDebugVars(body: String): Pair<Long, Long>? {
        val inbound =
            try {
                JSONObject(body).optJSONObject("stats")?.optJSONObject("inbound")
            } catch (_: Exception) {
                null
            } ?: return null
        var down = 0L
        var up = 0L
        var found = false
        for (name in inbound.keys()) {
            val entry = inbound.optJSONObject(name) ?: continue
            found = true
            down += entry.optLong("downlink", 0L)
            up += entry.optLong("uplink", 0L)
        }
        return if (found) down to up else null
    }

    /** Parses Prometheus text output; see [findCounter]. */
    fun parsePrometheus(body: String): Pair<Long, Long>? {
        val down = findCounter(body, "downlink") ?: return null
        val up = findCounter(body, "uplink") ?: return null
        return down to up
    }

    /**
     * Prometheus output is line based: `metric_name{labels} value`.
     * Xray exposes global traffic counters; per-inbound counters are used as
     * a fallback if the metric set changes between Xray versions.
     */
    fun findCounter(
        body: String,
        direction: String,
    ): Long? {
        var bestScore = -1
        var bestValue: Long? = null
        for (line in body.lineSequence()) {
            val trimmed = line.trim()
            if (trimmed.isEmpty() || trimmed.startsWith("#")) continue
            val space = trimmed.lastIndexOf(' ')
            if (space <= 0) continue
            val value = trimmed.substring(space + 1).toDoubleOrNull() ?: continue
            val metric = trimmed.substring(0, space)
            val name = metric.substringBefore('{')
            if (!name.contains("bytes") || !name.contains(direction)) continue
            val score =
                when {
                    name.contains("traffic") && !name.contains("inbound") && !name.contains("outbound") -> 4
                    name.contains("traffic") -> 3
                    name.contains("outbound") -> 2
                    name.contains("inbound") -> 1
                    else -> 0
                }
            if (score > bestScore || (score == bestScore && value > (bestValue ?: -1L))) {
                bestScore = score
                bestValue = value.toLong()
            }
        }
        return bestValue
    }
}
