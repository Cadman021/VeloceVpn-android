package com.cadman.veloce

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TunnelStatsTest {
    @Test
    fun debugVarsSumsInboundCountersOnly() {
        val body =
            """
            {"cmdline":["gojni"],"memstats":{"Alloc":10300136},
             "stats":{"inbound":{"socks-in":{"downlink":194,"uplink":237},
                                "tun-in":{"downlink":60221,"uplink":50192}},
                      "outbound":{"proxy":{"downlink":74611,"uplink":135958},
                                  "direct":{"downlink":0,"uplink":0}},
                      "user":{}}}
            """.trimIndent()

        assertEquals(60415L to 50429L, TunnelStats.parseDebugVars(body))
    }

    @Test
    fun debugVarsWithoutStatsIsRejected() {
        // /debug/vars before Xray registers the stats handler answers with the
        // memstats dump only; that is "no counter yet", not zero traffic.
        assertNull(TunnelStats.parseDebugVars("""{"memstats":{"Alloc":1},"stats":{}}"""))
        assertNull(TunnelStats.parseDebugVars("""{"stats":{"user":{}}}"""))
        assertNull(TunnelStats.parseDebugVars("not json"))
    }

    @Test
    fun prometheusGlobalTrafficCounterWins() {
        val body =
            """
            # HELP xray_traffic some help
            xray_system_inbounds_socks_in_bytes{protocol="socks"} 100.0
            xray_traffic_inbound_downlink_bytes 5000.0
            xray_traffic_outbound_downlink_bytes 4990.0
            xray_traffic_inbound_uplink_bytes 7000.0
            xray_traffic_outbound_uplink_bytes 6990.0
            """.trimIndent()

        assertEquals(5000L to 7000L, TunnelStats.parsePrometheus(body))
    }

    @Test
    fun prometheusWithoutCountersIsRejected() {
        assertNull(TunnelStats.parsePrometheus("# no counters here\n"))
        assertNull(TunnelStats.findCounter("xray_uptime_seconds 12", "downlink"))
    }
}
