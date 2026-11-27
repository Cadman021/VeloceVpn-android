package com.cadman.veloce

import org.json.JSONArray
import org.json.JSONObject
import java.net.Inet6Address
import java.net.InetAddress
import java.util.Locale

/**
 * Builds the Xray config that the app is willing to run.
 *
 * Server configs are treated as untrusted input. In particular, all inbound
 * listeners are replaced with our TUN and loopback-SOCKS listeners so a
 * compromised or malformed config cannot expose a proxy on the LAN. The
 * final root is rebuilt from an allowlist; only a supported proxy outbound
 * and validated block rules are taken from the server. The function also
 * provides the loopback metrics endpoint used for tunnel traffic accounting.
 */
object XrayConfigBuilder {
    const val METRICS_PORT = 49227
    private const val MAX_CONFIG_BYTES = 2_000_000
    private const val MAX_EXCLUSIONS = 1_000
    private const val MAX_BACKEND_RULES = 512
    private const val MAX_RULE_ENTRIES = 4_096

    private val ipv4Pattern = Regex("^\\d{1,3}(\\.\\d{1,3}){3}$")
    private val ipv6Pattern = Regex("^[0-9a-fA-F:]+$")
    private val geoNamePattern = Regex("^[A-Za-z0-9_.!@-]+$")

    // Only protocols the app itself can parse are accepted as the proxy. This
    // also rejects freedom/blackhole/dns/loopback, which would route around
    // the tunnel even if the outbound tag looked harmless.
    private val proxyProtocols = setOf("vless", "vmess", "trojan", "shadowsocks")
    private val blockTags = setOf("block", "blocked", "blackhole")
    private val blockRuleKeys = setOf("type", "domain", "ip", "outboundTag")

    fun build(
        rawConfig: String,
        tunFd: Int,
        socksPort: Int,
        excludedIpsDomains: List<String>,
        mtu: Int,
        metricsPort: Int = METRICS_PORT,
    ): JSONObject {
        require(rawConfig.toByteArray(Charsets.UTF_8).size <= MAX_CONFIG_BYTES) {
            "config_too_large"
        }
        require(tunFd > 0) { "invalid_tun_fd" }
        require(socksPort in 1024..65535) { "invalid_socks_port" }
        require(metricsPort in 1024..65535) { "invalid_metrics_port" }

        // The downloaded JSON is only a source of outbounds and filtered
        // routing rules. The returned config is rebuilt from an allowlist so
        // unknown top-level fields can never reach Xray.
        val serverConfig =
            try {
                JSONObject(rawConfig)
            } catch (_: Exception) {
                throw IllegalArgumentException("invalid_config_json")
            }

        val outbounds =
            serverConfig.optJSONArray("outbounds")
                ?: throw IllegalArgumentException("missing_outbounds")

        // Rebuild outbounds with one proxy, a canonical block outbound, and
        // app-owned direct/dns-out entries. Unknown outbounds are dropped
        // because Xray uses the first outbound as its default route.
        val sanitizedOutbounds = JSONArray()
        var proxyOutbound: JSONObject? = null
        for (i in 0 until outbounds.length()) {
            val outbound = outbounds.optJSONObject(i) ?: continue
            val tag = outbound.optString("tag")
            when {
                tag == "proxy" -> {
                    if (proxyOutbound != null) continue
                    proxyOutbound = sanitizeProxyOutbound(outbound)
                }
                // Block rules are rewritten to the one canonical block
                // outbound below, so a server-supplied copy is unnecessary.
                tag in blockTags -> Unit
                // The app owns these two outbounds; never trust a server copy.
                tag == "direct" || tag == "dns-out" -> Unit
                else -> Unit
            }
        }
        val proxy = proxyOutbound ?: throw IllegalArgumentException("missing_proxy_outbound")
        // The proxy must be first so Xray's default route cannot fall through
        // to a direct/block outbound.
        sanitizedOutbounds.put(proxy)
        sanitizedOutbounds.put(
            JSONObject()
                .put("tag", "block")
                .put("protocol", "blackhole"),
        )
        sanitizedOutbounds.put(
            JSONObject()
                .put("tag", "direct")
                .put("protocol", "freedom"),
        )
        sanitizedOutbounds.put(
            JSONObject()
                .put("tag", "dns-out")
                .put("protocol", "dns"),
        )

        val inbounds =
            JSONArray()
                .put(
                    JSONObject().apply {
                        put("tag", "tun-in")
                        put("protocol", "tun")
                        put(
                            "settings",
                            JSONObject().apply {
                                put("name", "tun0")
                                put("mtu", mtu)
                            },
                        )
                        put(
                            "sniffing",
                            JSONObject().apply {
                                put("enabled", true)
                                put(
                                    "destOverride",
                                    JSONArray().put("http").put("tls").put("quic"),
                                )
                                put("routeOnly", false)
                            },
                        )
                    },
                )
                .put(
                    JSONObject().apply {
                        put("tag", "socks-in")
                        put("protocol", "socks")
                        put("listen", "127.0.0.1")
                        put("port", socksPort)
                        put(
                            "settings",
                            JSONObject().apply {
                                put("auth", "noauth")
                                put("udp", false)
                            },
                        )
                    },
                )

        val rules = JSONArray()

        val exclusions = sanitizeExclusions(excludedIpsDomains)
        if (exclusions.first.length() > 0 || exclusions.second.length() > 0) {
            rules.put(
                JSONObject().apply {
                    put("type", "field")
                    if (exclusions.first.length() > 0) put("domain", exclusions.first)
                    if (exclusions.second.length() > 0) put("ip", exclusions.second)
                    put("outboundTag", "direct")
                },
            )
        }

        // Loopback SOCKS is only used by the app's own health probe. Keep it
        // ahead of provider rules so an ad-block rule cannot cut the probe and
        // cause a reconnect loop.
        rules.put(
            JSONObject()
                .put("type", "field")
                .put("inboundTag", JSONArray().put("socks-in"))
                .put("port", "53")
                .put("outboundTag", "dns-out"),
        )
        rules.put(
            JSONObject()
                .put("type", "field")
                .put("inboundTag", JSONArray().put("socks-in"))
                .put("outboundTag", "proxy"),
        )

        // Provider rules are limited to validated block rules. The app owns
        // proxy, direct, DNS and health-probe routing, so a backend cannot
        // turn an ad-block entry into a direct route or a catch-all block.
        var backendRuleCount = 0
        val serverRules = serverConfig.optJSONObject("routing")?.optJSONArray("rules")
        if (serverRules != null) {
            for (i in 0 until serverRules.length()) {
                if (backendRuleCount >= MAX_BACKEND_RULES) break
                val rule = serverRules.optJSONObject(i) ?: continue
                val sanitized = sanitizeBlockRule(rule) ?: continue
                rules.put(sanitized)
                backendRuleCount++
            }
        }

        rules.put(
            JSONObject()
                .put("type", "field")
                .put("inboundTag", JSONArray().put("tun-in"))
                .put("port", "53")
                .put("outboundTag", "dns-out"),
        )
        rules.put(
            JSONObject()
                .put("type", "field")
                .put("inboundTag", JSONArray().put("tun-in"))
                .put("outboundTag", "proxy"),
        )

        val routing =
            JSONObject()
                .put("domainStrategy", "IPIfNonMatch")
                .put("rules", rules)

        val dns =
            JSONObject().put(
                "servers",
                JSONArray()
                    .put("https://1.1.1.1/dns-query")
                    .put("https://[2606:4700:4700::1111]/dns-query")
                    .put("1.1.1.1")
                    .put("2606:4700:4700::1111"),
            )

        val policy =
            JSONObject().put(
                "system",
                JSONObject()
                    .put("statsInboundUplink", true)
                    .put("statsInboundDownlink", true)
                    .put("statsOutboundUplink", true)
                    .put("statsOutboundDownlink", true),
            )

        // Build a new root instead of deleting known-bad keys from the server
        // object. Anything not listed here is intentionally discarded.
        return JSONObject()
            .put("outbounds", sanitizedOutbounds)
            .put("inbounds", inbounds)
            .put("routing", routing)
            .put("dns", dns)
            .put("stats", JSONObject())
            .put("policy", policy)
            .put(
                "metrics",
                JSONObject()
                    .put("tag", "metrics")
                    .put("listen", "127.0.0.1:$metricsPort"),
            )
            .put("env", JSONObject().put("xray.tun.fd", tunFd.toString()))
    }

    private fun sanitizeProxyOutbound(outbound: JSONObject): JSONObject {
        val protocol = outbound.optString("protocol").lowercase(Locale.ROOT)
        if (protocol !in proxyProtocols) {
            throw IllegalArgumentException("invalid_proxy_outbound")
        }
        val settings = outbound.optJSONObject("settings")
        if (settings == null || settings.length() == 0) {
            throw IllegalArgumentException("invalid_proxy_outbound")
        }
        val sanitized =
            JSONObject()
                .put("tag", "proxy")
                .put("protocol", protocol)
                .put("settings", settings)

        val streamSettings = outbound.optJSONObject("streamSettings")
        if (streamSettings != null) {
            sanitized.put("streamSettings", streamSettings)
        } else if (outbound.has("streamSettings") && !outbound.isNull("streamSettings")) {
            throw IllegalArgumentException("invalid_proxy_outbound")
        }

        val mux = outbound.optJSONObject("mux")
        if (mux != null) {
            sanitized.put("mux", mux)
        } else if (outbound.has("mux") && !outbound.isNull("mux")) {
            throw IllegalArgumentException("invalid_proxy_outbound")
        }
        return sanitized
    }

    private fun sanitizeBlockRule(rule: JSONObject): JSONObject? {
        if (rule.optString("type", "field") != "field") return null
        if (rule.optString("outboundTag") !in blockTags) return null
        // Reject rules with scope matchers we do not understand. Dropping a
        // port/source scope would silently widen a block rule.
        if (rule.keys().asSequence().any { it !in blockRuleKeys }) return null
        if (rule.has("domain") && rule.optJSONArray("domain") == null) return null
        if (rule.has("ip") && rule.optJSONArray("ip") == null) return null

        val domains = sanitizeBlockDomains(rule.optJSONArray("domain"))
        val ips = sanitizeBlockIps(rule.optJSONArray("ip"))
        if (domains.length() == 0 && ips.length() == 0) return null

        return JSONObject().apply {
            put("type", "field")
            if (domains.length() > 0) put("domain", domains)
            if (ips.length() > 0) put("ip", ips)
            // All block tags are rewritten to the canonical block outbound.
            put("outboundTag", "block")
        }
    }

    private fun sanitizeBlockDomains(values: JSONArray?): JSONArray {
        val domains = JSONArray()
        if (values == null) return domains
        val seen = HashSet<String>()
        for (i in 0 until minOf(values.length(), MAX_RULE_ENTRIES)) {
            val raw = values.opt(i) as? String ?: continue
            val normalized = normalizeBlockDomain(raw.trim()) ?: continue
            if (seen.add(normalized)) domains.put(normalized)
        }
        return domains
    }

    private fun normalizeBlockDomain(value: String): String? {
        if (value.isEmpty() || value.length > 253) return null
        if (value.any { it.isWhitespace() }) return null
        if (value.startsWith("geosite:")) {
            val name = value.substringAfter(':')
            if (name.isEmpty() || name.length > 128) return null
            return if (geoNamePattern.matches(name)) value else null
        }
        // regexp causes parser/runtime differences between cores and is not
        // used by the backend fixtures. Keep the matcher grammar small.
        if (value.startsWith("regexp:")) return null
        if (value.startsWith("keyword:")) {
            val keyword = value.substringAfter(':')
            if (keyword.isEmpty() || keyword.length > 128) return null
            return value
        }
        if (value.startsWith("domain:") || value.startsWith("full:")) {
            if (value.substringAfter(':').contains('*')) return null
            return if (isDomainLiteral(value)) value else null
        }
        if (value.startsWith("*.")) {
            val domain = value.substring(2)
            if (domain.contains('*') || !isDomainLiteral(domain)) return null
            return "domain:$domain"
        }
        if (value.contains('*')) return null
        if (looksLikeIpLiteral(value)) return null
        return if (isDomainLiteral(value)) value else null
    }

    private fun sanitizeBlockIps(values: JSONArray?): JSONArray {
        val ips = JSONArray()
        if (values == null) return ips
        val seen = HashSet<String>()
        for (i in 0 until minOf(values.length(), MAX_RULE_ENTRIES)) {
            val raw = values.opt(i) as? String ?: continue
            val item = raw.trim()
            if (item.isEmpty() || item.length > 128) continue
            // Refuse the two trivial catch-all prefixes. A backend can still
            // craft broad blocks, but it should not be a one-line config bug.
            if (item == "0.0.0.0/0" || item == "::/0") continue
            val normalized =
                if (item.startsWith("geoip:")) {
                    val name = item.substringAfter(':')
                    if (name.isEmpty() || name.length > 128 || !geoNamePattern.matches(name)) {
                        continue
                    }
                    item
                } else if (isIpLiteral(item)) {
                    item
                } else {
                    continue
                }
            if (seen.add(normalized)) ips.put(normalized)
        }
        return ips
    }

    private fun sanitizeExclusions(values: List<String>): Pair<JSONArray, JSONArray> {
        val domains = JSONArray()
        val ips = JSONArray()
        val seen = HashSet<String>()
        for (value in values.take(MAX_EXCLUSIONS)) {
            val item = value.trim()
            if (item.isEmpty() || item.length > 253) continue
            if (item.any { it == '\n' || it == '\r' || it.isWhitespace() }) continue
            if (!seen.add(item)) continue
            if (isIpLiteral(item)) {
                ips.put(item)
            } else if (looksLikeIpLiteral(item)) {
                // A malformed IPv4/IPv6/CIDR must not fall through and become
                // a domain exclusion (e.g. 999.999.999.999).
                continue
            } else if (isDomainLiteral(item)) {
                // The UI accepts `*.example.com`; Xray's domain matcher uses
                // the `domain:` prefix for suffix matching.
                domains.put(if (item.startsWith("*.")) "domain:${item.substring(2)}" else item)
            }
        }
        return domains to ips
    }

    private fun isIpLiteral(value: String): Boolean {
        val address = value.substringBefore('/')
        val prefix = value.substringAfter('/', "")
        // Reject partial/junk suffixes such as 1.2.3.4/24/8.
        if (prefix.isNotEmpty() && prefix.toIntOrNull()?.let { it in 0..128 } != true) {
            return false
        }
        if (address.contains(':')) {
            if (!ipv6Pattern.matches(address)) return false
            if (prefix.isNotEmpty() && prefix.toInt() !in 0..128) return false
            return isValidIpv6(address)
        }
        if (!ipv4Pattern.matches(address)) return false
        val octets = address.split('.')
        if (!octets.all { it.toIntOrNull()?.let { octet -> octet in 0..255 } == true }) return false
        // Leading zeros are ambiguous (some parsers treat them as octal).
        if (octets.any { it.length > 1 && it.startsWith('0') }) return false
        // IPv4 prefixes are at most /32, even though the shared prefix parser
        // above allows up to /128 for IPv6.
        if (prefix.isNotEmpty() && prefix.toInt() !in 0..32) return false
        return true
    }

    private fun isValidIpv6(address: String): Boolean =
        try {
            InetAddress.getByName(address) is Inet6Address
        } catch (_: Exception) {
            false
        }

    /** True when a bad value was clearly meant as an IP/CIDR, not a domain. */
    private fun looksLikeIpLiteral(value: String): Boolean {
        val address = value.substringBefore('/')
        return address.contains(':') || address.matches(Regex("^[0-9.]+$"))
    }

    private fun isDomainLiteral(value: String): Boolean {
        if (value.startsWith("regexp:")) return false
        if (value.startsWith("geosite:")) return false
        if (value.startsWith("geoip:")) return false
        val domain = value.removePrefix("domain:").removePrefix("full:").removePrefix("*.")
        if (domain.isEmpty() || domain.length > 253) return false
        if (domain.startsWith('.') || domain.endsWith('.') || domain.contains("..")) {
            return false
        }
        return domain.all { it.isLetterOrDigit() || it == '-' || it == '.' }
    }
}
