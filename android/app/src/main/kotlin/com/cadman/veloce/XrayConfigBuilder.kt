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
 * final root is rebuilt from an allowlist; server top-level fields other than
 * outbounds and filtered routing rules are discarded. The function also
 * provides the loopback metrics endpoint used for tunnel traffic accounting.
 */
object XrayConfigBuilder {
    const val METRICS_PORT = 49227
    private const val MAX_CONFIG_BYTES = 2_000_000
    private const val MAX_EXCLUSIONS = 1_000

    private val ipv4Pattern = Regex("^\\d{1,3}(\\.\\d{1,3}){3}$")
    private val ipv6Pattern = Regex("^[0-9a-fA-F:]+$")

    // A config may name its proxy outbound anything, but an outbound tagged
    // `proxy` must not itself be a direct/blocking protocol. Otherwise a
    // malicious server config could make the VPN send traffic outside the
    // tunnel while still looking "connected".
    private val nonProxyProtocols = setOf("freedom", "blackhole", "dns", "loopback")
    private val blockTags = setOf("block", "blocked", "blackhole")
    private val safeRuleOutbounds = setOf("proxy", "dns-out", "block", "blocked", "blackhole")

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

        // Rebuild the outbound list with canonical direct/dns-out entries.
        // This also removes duplicate proxy tags and any direct outbound whose
        // protocol was swapped for something that is not actually direct.
        val sanitizedOutbounds = JSONArray()
        var proxyOutbound: JSONObject? = null
        val blockOutbounds = JSONArray()
        val seenBlockTags = mutableSetOf<String>()
        for (i in 0 until outbounds.length()) {
            val outbound = outbounds.optJSONObject(i) ?: continue
            val tag = outbound.optString("tag")
            when {
                tag == "proxy" -> {
                    if (proxyOutbound != null) continue
                    val protocol = outbound.optString("protocol").lowercase(Locale.ROOT)
                    if (protocol.isEmpty() || protocol in nonProxyProtocols) {
                        throw IllegalArgumentException("invalid_proxy_outbound")
                    }
                    proxyOutbound = outbound
                }
                tag in blockTags -> {
                    // Keep the tag that provider rules reference, but force
                    // the protocol so a `block` rule cannot become `direct`.
                    if (!seenBlockTags.add(tag)) continue
                    blockOutbounds.put(
                        JSONObject()
                            .put("tag", tag)
                            .put("protocol", "blackhole"),
                    )
                }
                // The app owns these two outbounds; never trust a server copy.
                tag == "direct" || tag == "dns-out" -> Unit
                // Drop unreferenced outbounds. Xray uses the first outbound as
                // the default route, so an unknown `freedom` entry here would
                // bypass the proxy even if every routing rule was removed.
                else -> Unit
            }
        }
        val proxy = proxyOutbound ?: throw IllegalArgumentException("missing_proxy_outbound")
        // The proxy must be first so Xray's default route cannot fall through
        // to a direct/block outbound.
        sanitizedOutbounds.put(proxy)
        for (i in 0 until blockOutbounds.length()) {
            sanitizedOutbounds.put(blockOutbounds.getJSONObject(i))
        }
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

        // Preserve provider rules such as ad-blocking, but never keep an
        // inboundTag that points at a listener we removed, a rule that routes
        // around the proxy via `direct`, or a balancer whose selector can
        // choose an arbitrary outbound. Exclusions are the only rules allowed
        // to use direct, and they were added above with validated values.
        val serverRules = serverConfig.optJSONObject("routing")?.optJSONArray("rules")
        if (serverRules != null) {
            for (i in 0 until serverRules.length()) {
                val rule = serverRules.optJSONObject(i) ?: continue
                if (!isSafeRule(rule)) continue
                rules.put(rule)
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

    private fun isSafeRule(rule: JSONObject): Boolean {
        // balancerTag selects an outbound at runtime and bypasses the
        // outboundTag check below.
        if (rule.has("balancerTag")) return false
        // Reject external rule-set references. Every matcher must be inline
        // so it can be validated here.
        if (rule.has("ruleSet")) return false
        if (!rule.has("outboundTag")) return false
        if (rule.optString("outboundTag") !in safeRuleOutbounds) return false
        return !hasUnknownInboundTag(rule)
    }

    private fun hasUnknownInboundTag(rule: JSONObject): Boolean {
        val tags = rule.optJSONArray("inboundTag") ?: return false
        for (i in 0 until tags.length()) {
            if (tags.optString(i) !in setOf("tun-in", "socks-in")) return true
        }
        return false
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
