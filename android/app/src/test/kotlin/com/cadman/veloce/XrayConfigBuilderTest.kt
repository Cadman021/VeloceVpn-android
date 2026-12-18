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
            {"tag": "proxy", "protocol": "vless", "settings": {"vnext": []}},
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
                {"tag": "proxy", "protocol": "vless", "settings": {"vnext": []}}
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
                {"tag": "proxy", "protocol": "vless", "settings": {"vnext": []}}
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
    fun keepsRealAdBlockShapeAndDropsAppOwnedRules() {
        val config = """
            {
              "log": {"loglevel": "warning"},
              "dns": {"servers": ["8.8.8.8"]},
              "inbounds": [
                {"tag": "rogue", "protocol": "http", "listen": "0.0.0.0", "port": 8080}
              ],
              "outbounds": [
                {
                  "tag": "proxy",
                  "protocol": "vless",
                  "settings": {
                    "vnext": [
                      {
                        "address": "example.com",
                        "port": 443,
                        "users": [
                          {"id": "00000000-0000-0000-0000-000000000000", "encryption": "none"}
                        ]
                      }
                    ]
                  },
                  "streamSettings": {
                    "network": "tcp",
                    "security": "reality",
                    "realitySettings": {"serverName": "example.com"}
                  }
                },
                {"tag": "direct", "protocol": "freedom"},
                {"tag": "dns-out", "protocol": "dns"},
                {"tag": "api", "protocol": "freedom"},
                {"tag": "block", "protocol": "blackhole"}
              ],
              "routing": {
                "domainStrategy": "IPIfNonMatch",
                "rules": [
                  {"type": "field", "inboundTag": ["api"], "outboundTag": "api"},
                  {"type": "field", "network": "udp,tcp", "port": "53", "outboundTag": "dns-out"},
                  {"type": "field", "domain": ["geosite:category-ads-all"], "outboundTag": "block"}
                ]
              }
            }
        """.trimIndent()

        val built = XrayConfigBuilder.build(
            rawConfig = config,
            tunFd = 4,
            socksPort = 10808,
            excludedIpsDomains = emptyList(),
            mtu = 1400,
            geositePath = geositeAssetPath(),
        )

        val outbounds = built.getJSONArray("outbounds")
        val tags = (0 until outbounds.length()).map { outbounds.getJSONObject(it).getString("tag") }
        assertEquals(listOf("proxy", "block", "direct", "dns-out"), tags)

        val proxy = outbounds.getJSONObject(0)
        assertEquals("vless", proxy.getString("protocol"))
        assertEquals(
            setOf("tag", "protocol", "settings", "streamSettings"),
            proxy.keys().asSequence().toSet(),
        )
        assertEquals("reality", proxy.getJSONObject("streamSettings").getString("security"))

        var hasAdBlockRule = false
        var hasApiRule = false
        var hasUntaggedDnsRule = false
        val rules = built.getJSONObject("routing").getJSONArray("rules")
        for (i in 0 until rules.length()) {
            val rule = rules.getJSONObject(i)
            val inbound = rule.optJSONArray("inboundTag")?.optString(0)
            if (inbound == "api") hasApiRule = true
            if (!rule.has("inboundTag") && rule.optString("port") == "53") {
                hasUntaggedDnsRule = true
            }
            val blockDomains = rule.optJSONArray("domain")
            if (rule.optString("outboundTag") == "block" && blockDomains != null) {
                // geosite:category-ads-all is expanded into explicit matchers
                // from the bundled geosite.dat; the raw token must not remain.
                for (j in 0 until blockDomains.length()) {
                    val value = blockDomains.getString(j)
                    assertFalse(value.startsWith("geosite:"))
                    if (value == "domain:2mdn.net" || value == "full:xray.mail.ru") {
                        hasAdBlockRule = true
                    }
                }
            }
        }
        assertFalse(hasApiRule)
        assertFalse(hasUntaggedDnsRule)
        assertTrue(hasAdBlockRule)
    }

    @Test
    fun keepsOnlyValidatedBlockRules() {
        val config = """
            {
              "outbounds": [
                {"tag": "proxy", "protocol": "vless", "settings": {"vnext": []}}
              ],
              "routing": {
                "rules": [
                  {"type": "field", "domain": ["geosite:category-ads-all"], "outboundTag": "block"},
                  {"type": "field", "domain": ["ads.example"], "outboundTag": "block"},
                  {"type": "field", "ip": ["10.0.0.0/8", "2001:db8::/32"], "outboundTag": "block"},
                  {"type": "field", "domain": ["bad.example"], "outboundTag": "proxy"},
                  {"type": "field", "domain": ["scope.example"], "port": "443", "outboundTag": "block"},
                  {"type": "field", "domain": ["regexp:.*"], "outboundTag": "block"},
                  {"type": "field", "ip": ["0.0.0.0/0", "::/0"], "outboundTag": "block"},
                  {"type": "field", "domain": [""], "outboundTag": "block"},
                  {"type": "field", "outboundTag": "block"},
                  {"type": "field", "domain": ["wild.example"], "inboundTag": ["tun-in"], "outboundTag": "block"}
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
            geositePath = geositeAssetPath(),
        )

        val domains = mutableSetOf<String>()
        val ips = mutableSetOf<String>()
        var blockRuleCount = 0
        val rules = built.getJSONObject("routing").getJSONArray("rules")
        for (i in 0 until rules.length()) {
            val rule = rules.getJSONObject(i)
            if (rule.optString("outboundTag") != "block") continue
            blockRuleCount++
            val ruleDomains = rule.optJSONArray("domain")
            if (ruleDomains != null) {
                for (j in 0 until ruleDomains.length()) domains.add(ruleDomains.getString(j))
            }
            val ruleIps = rule.optJSONArray("ip")
            if (ruleIps != null) {
                for (j in 0 until ruleIps.length()) ips.add(ruleIps.getString(j))
            }
        }

        assertEquals(3, blockRuleCount)
        // geosite:category-ads-all was expanded from geosite.dat.
        assertTrue(domains.contains("domain:2mdn.net"))
        assertTrue(domains.contains("full:xray.mail.ru"))
        assertFalse(domains.any { it.startsWith("geosite:") })
        assertTrue(domains.contains("ads.example"))
        assertTrue(ips.contains("10.0.0.0/8"))
        assertTrue(ips.contains("2001:db8::/32"))
        for (dropped in listOf("bad.example", "scope.example", "wild.example", "")) {
            assertFalse(domains.contains(dropped))
        }
        // Provider-supplied literal regexp rules are rejected; the only regexp
        // entries come from the bundled geosite data.
        assertFalse(domains.contains("regexp:.*"))
        assertFalse(ips.contains("0.0.0.0/0"))
        assertFalse(ips.contains("::/0"))
    }

    @Test
    fun keepsOnlySupportedProxyFields() {
        val config = """
            {
              "outbounds": [
                {
                  "tag": "proxy",
                  "protocol": "VLESS",
                  "settings": {"vnext": []},
                  "streamSettings": {"network": "tcp"},
                  "mux": {"enabled": false},
                  "proxySettings": {"tag": "direct"},
                  "sendThrough": "0.0.0.0",
                  "unknown": "value"
                }
              ]
            }
        """.trimIndent()

        val built = XrayConfigBuilder.build(
            rawConfig = config,
            tunFd = 1,
            socksPort = 10808,
            excludedIpsDomains = emptyList(),
            mtu = 1400,
        )

        val proxy = built.getJSONArray("outbounds").getJSONObject(0)
        assertEquals("proxy", proxy.getString("tag"))
        assertEquals("vless", proxy.getString("protocol"))
        assertEquals(
            setOf("tag", "protocol", "settings", "streamSettings", "mux"),
            proxy.keys().asSequence().toSet(),
        )
        assertEquals("tcp", proxy.getJSONObject("streamSettings").getString("network"))
        assertFalse(proxy.has("proxySettings"))
        assertFalse(proxy.has("sendThrough"))
        assertFalse(proxy.has("unknown"))
    }

    @Test
    fun acceptsSupportedProxyProtocols() {
        for (protocol in listOf("vless", "vmess", "trojan", "shadowsocks", "VLESS")) {
            val built = XrayConfigBuilder.build(
                rawConfig = """{"outbounds":[{"tag":"proxy","protocol":"$protocol","settings":{"servers":[]}}]}""",
                tunFd = 1,
                socksPort = 10808,
                excludedIpsDomains = emptyList(),
                mtu = 1400,
            )
            assertEquals(
                protocol.lowercase(),
                built.getJSONArray("outbounds").getJSONObject(0).getString("protocol"),
            )
        }
    }

    @Test
    fun rejectsProxyWithoutSettings() {
        try {
            XrayConfigBuilder.build(
                rawConfig = """{"outbounds":[{"tag":"proxy","protocol":"vless"}]}""",
                tunFd = 1,
                socksPort = 10808,
                excludedIpsDomains = emptyList(),
                mtu = 1400,
            )
            fail("proxy without settings must be rejected")
        } catch (expected: IllegalArgumentException) {
            assertEquals("invalid_proxy_outbound", expected.message)
        }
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
                {"tag": "proxy", "protocol": "vless", "settings": {"vnext": []}},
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
                {"tag": "proxy", "protocol": "vless", "settings": {"vnext": []}},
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
        val backendDomains = mutableSetOf<String>()
        for (i in 0 until rules.length()) {
            val rule = rules.getJSONObject(i)
            assertFalse(rule.has("balancerTag"))
            val tag = rule.optString("outboundTag")
            assertFalse(tag == "direct")
            assertFalse(tag == "custom")
            if (tag == "block") hasBlockRule = true
            val domains = rule.optJSONArray("domain")
            if (domains != null) {
                for (j in 0 until domains.length()) backendDomains.add(domains.getString(j))
            }
        }
        assertTrue(hasBlockRule)
        assertTrue(backendDomains.contains("blocked.example"))
        // Backend proxy/direct/custom rules are dropped. The app's final
        // tun-in rule still uses `proxy`, so check the domains instead.
        for (domain in listOf("ads.example", "rogue.example", "balancer.example", "custom.example", "proxied.example")) {
            assertFalse(backendDomains.contains(domain))
        }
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
    fun rejectsUnsupportedProxyProtocols() {
        for (protocol in listOf("freedom", "blackhole", "dns", "loopback", "http", "socks", "tun", "")) {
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

    private fun geositeAssetPath(): String {
        // Gradle runs unit tests with the module directory as working dir.
        val candidates = listOf(
            "src/main/assets/xray/geosite.dat",
            "app/src/main/assets/xray/geosite.dat",
        )
        return candidates.firstOrNull { java.io.File(it).isFile }
            ?: error("geosite.dat not found for tests")
    }

    @Test
    fun dropsGeositeRuleWhenDataIsUnavailable() {
        val config = """
            {
              "outbounds": [
                {"tag": "proxy", "protocol": "vless", "settings": {"vnext": []}}
              ],
              "routing": {
                "rules": [
                  {"type": "field", "domain": ["geosite:category-ads-all"], "outboundTag": "block"},
                  {"type": "field", "domain": ["ads.example"], "outboundTag": "block"}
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

        val domains = mutableSetOf<String>()
        val rules = built.getJSONObject("routing").getJSONArray("rules")
        for (i in 0 until rules.length()) {
            val rule = rules.getJSONObject(i)
            if (rule.optString("outboundTag") != "block") continue
            val ruleDomains = rule.optJSONArray("domain") ?: continue
            for (j in 0 until ruleDomains.length()) domains.add(ruleDomains.getString(j))
        }
        // Without geosite data the unexpandable rule is dropped, never passed
        // through to Xray as an unreadable `geosite:` token; other rules stay.
        assertFalse(domains.any { it.startsWith("geosite:") })
        assertTrue(domains.contains("ads.example"))
    }

    @Test
    fun geositeIndexParsesRootFullKeywordAndRegexEntries() {
        fun field(number: Int, bytes: ByteArray): ByteArray {
            val out = java.io.ByteArrayOutputStream()
            out.write((number shl 3) or 2)
            var len = bytes.size
            while (len >= 0x80) { out.write((len and 0x7f) or 0x80); len = len ushr 7 }
            out.write(len)
            out.write(bytes)
            return out.toByteArray()
        }
        fun varintField(number: Int, value: Int): ByteArray {
            val out = java.io.ByteArrayOutputStream()
            out.write((number shl 3) or 0)
            var v = value
            while (v >= 0x80) { out.write((v and 0x7f) or 0x80); v = v ushr 7 }
            out.write(v)
            return out.toByteArray()
        }
        fun domain(type: Int, value: String): ByteArray =
            varintField(1, type) + field(2, value.toByteArray())
        fun concat(vararg parts: ByteArray): ByteArray {
            val out = java.io.ByteArrayOutputStream()
            parts.forEach { out.write(it) }
            return out.toByteArray()
        }
        val site =
            concat(
                field(1, "CATEGORY-ADS-ALL".toByteArray()),
                field(2, domain(2, "ads.example")),
                field(2, domain(3, "full.example")),
                field(2, domain(0, "keyword-ads")),
                field(2, domain(1, "^ad\\.example\\.net$")),
            )
        val list = field(1, site)

        val index = XrayConfigBuilder.GeositeIndex.parse(list)!!
        val entries = index.domainsFor("category-ads-all")!!
        assertEquals(
            listOf(
                "domain:ads.example",
                "full:full.example",
                "keyword:keyword-ads",
                "regexp:^ad\\.example\\.net$",
            ),
            entries,
        )
    }
}
