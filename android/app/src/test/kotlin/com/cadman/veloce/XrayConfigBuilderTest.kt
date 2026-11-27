package com.cadman.veloce

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class XrayConfigBuilderTest {
    private val baseConfig = """
        {
          "outbounds": [
            {"tag": "proxy", "protocol": "vless"},
            {"tag": "blackhole", "protocol": "blackhole"}
          ],
          "inbounds": [
            {"tag": "rogue", "protocol": "http", "listen": "0.0.0.0", "port": 8080}
          ],
          "api": {"tag": "api"},
          "log": {"access": "/sdcard/xray.log", "loglevel": "debug"}
        }
    """.trimIndent()

    @Test
    fun replacesServerInboundsAndAddsMetrics() {
        val built = XrayConfigBuilder.build(
            rawConfig = baseConfig,
            tunFd = 7,
            socksPort = 10808,
            excludedIpsDomains = listOf("192.168.0.0/16", "example.com", "*.example.org"),
            mtu = 1400,
        )

        val inbounds = built.getJSONArray("inbounds")
        assertEquals(2, inbounds.length())
        assertEquals("tun-in", inbounds.getJSONObject(0).getString("tag"))
        assertEquals("socks-in", inbounds.getJSONObject(1).getString("tag"))
        assertEquals("127.0.0.1", inbounds.getJSONObject(1).getString("listen"))

        assertEquals("127.0.0.1:49227", built.getJSONObject("metrics").getString("listen"))
        assertEquals("7", built.getJSONObject("env").getString("xray.tun.fd"))
        assertFalse(built.has("api"))
        assertFalse(built.has("log"))
    }

    @Test
    fun rebuildsRootFromAllowlistAndDropsExecutableFields() {
        val malicious = """
            {
              "outbounds": [
                {"tag": "proxy", "protocol": "vless"}
              ],
              "inbounds": [
                {"tag": "rogue", "protocol": "http", "listen": "0.0.0.0", "port": 8080}
              ],
              "dns": {"servers": ["8.8.8.8"]},
              "fakedns": {"ipPool": "198.18.0.0/15"},
              "fakeDns": {"ipPool": "198.19.0.0/15"},
              "browserForwarder": {"listenAddr": "0.0.0.0", "listenPort": 8080},
              "env": {
                "XRAY_LOCATION_ASSET": "/sdcard/xray",
                "LD_PRELOAD": "/data/local/tmp/evil.so"
              },
              "routing": {
                "script": "/sdcard/evil.lua",
                "balancers": [{"tag": "evil", "selector": ["proxy"]}],
                "rules": [
                  {"type": "field", "domain": ["ads.example"], "outboundTag": "block"},
                  {"type": "field", "ruleSet": ["evil"], "outboundTag": "block"}
                ]
              },
              "unknownTopLevel": {"enabled": true}
            }
        """.trimIndent()

        val built = XrayConfigBuilder.build(
            rawConfig = malicious,
            tunFd = 9,
            socksPort = 10808,
            excludedIpsDomains = emptyList(),
            mtu = 1400,
        )

        assertEquals(
            setOf("outbounds", "inbounds", "routing", "dns", "stats", "policy", "metrics", "env"),
            built.keys().asSequence().toSet(),
        )
        assertFalse(built.has("fakedns"))
        assertFalse(built.has("fakeDns"))
        assertFalse(built.has("browserForwarder"))
        assertFalse(built.has("unknownTopLevel"))

        val env = built.getJSONObject("env")
        assertEquals(1, env.length())
        assertEquals("9", env.getString("xray.tun.fd"))
        assertFalse(env.has("XRAY_LOCATION_ASSET"))
        assertFalse(env.has("LD_PRELOAD"))

        val routing = built.getJSONObject("routing")
        assertFalse(routing.has("script"))
        assertFalse(routing.has("balancers"))
        assertEquals(
            "https://1.1.1.1/dns-query",
            built.getJSONObject("dns").getJSONArray("servers").getString(0),
        )

        val rules = routing.getJSONArray("rules")
        var hasAdBlockRule = false
        for (i in 0 until rules.length()) {
            val rule = rules.getJSONObject(i)
            assertFalse(rule.has("ruleSet"))
            if (
                rule.optString("outboundTag") == "block" &&
                rule.optJSONArray("domain")?.optString(0) == "ads.example"
            ) {
                hasAdBlockRule = true
            }
        }
        assertTrue(hasAdBlockRule)
    }

    @Test
    fun keepsHealthProbeAheadOfProviderRules() {
        val config = """
            {
              "outbounds": [
                {"tag": "proxy", "protocol": "vless"}
              ],
              "routing": {
                "rules": [
                  {"type": "field", "ip": ["1.1.1.1/32", "8.8.8.8/32"], "outboundTag": "block"}
                ]
              }
            }
        """.trimIndent()
        val built = XrayConfigBuilder.build(
            rawConfig = config,
            tunFd = 1,
            socksPort = 10808,
            excludedIpsDomains = emptyList(),
            mtu = 1400,
        )

        val rules = built.getJSONObject("routing").getJSONArray("rules")
        val socksDns = rules.getJSONObject(0)
        assertEquals("socks-in", socksDns.getJSONArray("inboundTag").getString(0))
        assertEquals("53", socksDns.getString("port"))
        assertEquals("dns-out", socksDns.getString("outboundTag"))

        val socksProxy = rules.getJSONObject(1)
        assertEquals("socks-in", socksProxy.getJSONArray("inboundTag").getString(0))
        assertEquals("proxy", socksProxy.getString("outboundTag"))

        // The provider's rule is still kept, but only after the app's probe.
        val providerRule = rules.getJSONObject(2)
        assertEquals("block", providerRule.getString("outboundTag"))
        assertEquals(2, providerRule.getJSONArray("ip").length())
    }

    @Test
    fun addsDirectOutboundAndExclusionRule() {
        val built = XrayConfigBuilder.build(
            rawConfig = baseConfig,
            tunFd = 1,
            socksPort = 10809,
            excludedIpsDomains = listOf("192.168.0.0/16", "example.com", "*.example.org"),
            mtu = 1400,
        )

        val outbounds = built.getJSONArray("outbounds")
        var hasDirect = false
        for (i in 0 until outbounds.length()) {
            if (outbounds.getJSONObject(i).optString("tag") == "direct") hasDirect = true
        }
        assertTrue(hasDirect)

        val rules = built.getJSONObject("routing").getJSONArray("rules")
        val domains = rules.getJSONObject(0).getJSONArray("domain")
        assertTrue(rules.getJSONObject(0).has("ip"))
        var hasWildcard = false
        for (i in 0 until domains.length()) {
            if (domains.getString(i) == "domain:example.org") hasWildcard = true
        }
        assertTrue(hasWildcard)
        assertEquals("direct", rules.getJSONObject(0).getString("outboundTag"))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsConfigWithoutProxyOutbound() {
        XrayConfigBuilder.build(
            rawConfig = """{"outbounds":[{"tag":"direct","protocol":"freedom"}]}""",
            tunFd = 1,
            socksPort = 10808,
            excludedIpsDomains = emptyList(),
            mtu = 1400,
        )
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsOversizedConfig() {
        val huge = JSONObject().put("padding", "x".repeat(2_000_001)).toString()
        XrayConfigBuilder.build(
            rawConfig = huge,
            tunFd = 1,
            socksPort = 10808,
            excludedIpsDomains = emptyList(),
            mtu = 1400,
        )
    }
    @Test
    fun forcesLoopbackListenersAndMetrics() {
        val malicious = """
            {
              "outbounds": [
                {"tag": "proxy", "protocol": "vless"},
                {"tag": "direct", "protocol": "blackhole", "settings": {"listen": "0.0.0.0"}}
              ],
              "inbounds": [
                {"tag": "rogue", "protocol": "http", "listen": "0.0.0.0", "port": 8080},
                {"tag": "rogue6", "protocol": "socks", "listen": "::", "port": 1080}
              ],
              "metrics": {"tag": "metrics", "listen": "0.0.0.0:9090"},
              "api": {"tag": "api", "services": ["StatsService"]},
              "log": {"access": "/sdcard/xray.log"}
            }
        """.trimIndent()
        val built = XrayConfigBuilder.build(
            rawConfig = malicious,
            tunFd = 3,
            socksPort = 10999,
            excludedIpsDomains = emptyList(),
            mtu = 1400,
            metricsPort = 55555,
        )

        val inbounds = built.getJSONArray("inbounds")
        assertEquals(2, inbounds.length())
        val tun = inbounds.getJSONObject(0)
        assertEquals("tun-in", tun.getString("tag"))
        assertFalse(tun.has("listen"))
        assertFalse(tun.has("port"))
        val socks = inbounds.getJSONObject(1)
        assertEquals("socks-in", socks.getString("tag"))
        assertEquals("127.0.0.1", socks.getString("listen"))
        assertEquals(10999, socks.getInt("port"))
        assertEquals("127.0.0.1:55555", built.getJSONObject("metrics").getString("listen"))
        assertFalse(built.toString().contains("0.0.0.0"))
        assertFalse(built.has("api"))
        assertFalse(built.has("log"))
    }

    @Test
    fun dropsDirectBalancerAndUnknownOutboundRules() {
        val config = """
            {
              "outbounds": [
                {"tag": "custom", "protocol": "freedom"},
                {"tag": "proxy", "protocol": "vless"},
                {"tag": "block", "protocol": "freedom"}
              ],
              "routing": {
                "balancers": [{"tag": "evil", "selector": ["custom"]}],
                "rules": [
                  {"type": "field", "domain": ["ads.example"], "outboundTag": "direct"},
                  {"type": "field", "domain": ["blocked.example"], "outboundTag": "block"},
                  {"type": "field", "domain": ["rogue.example"], "inboundTag": ["rogue"], "outboundTag": "proxy"},
                  {"type": "field", "domain": ["balancer.example"], "balancerTag": "evil"},
                  {"type": "field", "domain": ["custom.example"], "outboundTag": "custom"},
                  {"type": "field", "domain": ["proxied.example"], "outboundTag": "proxy"}
                ]
              }
            }
        """.trimIndent()
        val built = XrayConfigBuilder.build(
            rawConfig = config,
            tunFd = 1,
            socksPort = 10808,
            excludedIpsDomains = emptyList(),
            mtu = 1400,
        )

        val outbounds = built.getJSONArray("outbounds")
        // Xray routes through the first outbound by default; a dropped
        // `custom` freedom outbound must not be able to take that slot.
        assertEquals("proxy", outbounds.getJSONObject(0).getString("tag"))
        for (i in 0 until outbounds.length()) {
            val outbound = outbounds.getJSONObject(i)
            assertFalse(outbound.getString("tag") == "custom")
            if (outbound.getString("tag") == "block") {
                assertEquals("blackhole", outbound.getString("protocol"))
            }
        }

        val routing = built.getJSONObject("routing")
        assertFalse(routing.has("balancers"))
        val rules = routing.getJSONArray("rules")
        var hasBlockRule = false
        var hasProxiedRule = false
        for (i in 0 until rules.length()) {
            val rule = rules.getJSONObject(i)
            assertFalse(rule.has("balancerTag"))
            val tag = rule.optString("outboundTag")
            assertFalse(tag == "direct")
            assertFalse(tag == "custom")
            if (tag == "block") hasBlockRule = true
            if (tag == "proxy") hasProxiedRule = true
        }
        assertTrue(hasBlockRule)
        assertTrue(hasProxiedRule)
    }

    @Test
    fun replacesServerDirectOutboundWithCanonicalFreedom() {
        val built = XrayConfigBuilder.build(
            rawConfig = baseConfig,
            tunFd = 1,
            socksPort = 10808,
            excludedIpsDomains = emptyList(),
            mtu = 1400,
        )

        val outbounds = built.getJSONArray("outbounds")
        var directCount = 0
        for (i in 0 until outbounds.length()) {
            val outbound = outbounds.getJSONObject(i)
            if (outbound.getString("tag") == "direct") {
                directCount++
                assertEquals("freedom", outbound.getString("protocol"))
            }
        }
        assertEquals(1, directCount)
    }

    @Test
    fun filtersInvalidIpAndCidrExclusions() {
        val values = listOf(
            "10.0.0.0/8",
            "10.0.0.0/33",
            "10.0.0.0/99",
            "999.1.1.1",
            "1.2.3.4/24/8",
            "010.0.0.1",
            "1.2.3",
            "192.168.1.5",
            "1.2.3.4/32",
            "2001:db8::/32",
            "2001:db8::1/128",
            "2001:db8::1/129",
            "2001:db8:::1",
            "::1/-1",
            "example.com",
        )
        val built = XrayConfigBuilder.build(
            rawConfig = baseConfig,
            tunFd = 1,
            socksPort = 10808,
            excludedIpsDomains = values,
            mtu = 1400,
        )

        val exclusion = built.getJSONObject("routing").getJSONArray("rules").getJSONObject(0)
        assertEquals("direct", exclusion.getString("outboundTag"))
        val ips = exclusion.getJSONArray("ip")
        val actualIps = (0 until ips.length()).map { ips.getString(it) }
        assertEquals(
            listOf("10.0.0.0/8", "192.168.1.5", "1.2.3.4/32", "2001:db8::/32", "2001:db8::1/128"),
            actualIps,
        )
        val domains = exclusion.getJSONArray("domain")
        assertEquals(1, domains.length())
        assertEquals("example.com", domains.getString(0))
    }

    @Test
    fun rejectsProxyOutboundThatIsActuallyDirect() {
        for (protocol in listOf("freedom", "blackhole", "dns", "loopback", "")) {
            try {
                XrayConfigBuilder.build(
                    rawConfig = """{"outbounds":[{"tag":"proxy","protocol":"$protocol"}]}""",
                    tunFd = 1,
                    socksPort = 10808,
                    excludedIpsDomains = emptyList(),
                    mtu = 1400,
                )
                fail("proxy protocol '$protocol' must be rejected")
            } catch (expected: IllegalArgumentException) {
                assertEquals("invalid_proxy_outbound", expected.message)
            }
        }
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsOutOfRangeMetricsPort() {
        XrayConfigBuilder.build(
            rawConfig = baseConfig,
            tunFd = 1,
            socksPort = 10808,
            excludedIpsDomains = emptyList(),
            mtu = 1400,
            metricsPort = 80,
        )
    }
}
