package com.cadman.veloce

import org.json.JSONArray
import org.json.JSONObject
import java.io.File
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
    private const val MAX_BACKEND_BLOCK_ENTRIES = 20_000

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
        geositePath: String? = null,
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
        var blockEntryBudget = MAX_BACKEND_BLOCK_ENTRIES
        val geosite = GeositeIndex.load(geositePath)
        val serverRules = serverConfig.optJSONObject("routing")?.optJSONArray("rules")
        if (serverRules != null) {
            for (i in 0 until serverRules.length()) {
                if (backendRuleCount >= MAX_BACKEND_RULES) break
                val rule = serverRules.optJSONObject(i) ?: continue
                val expanded = sanitizeBlockRule(rule, geosite) ?: continue
                for (expandedRule in expanded) {
                    if (backendRuleCount >= MAX_BACKEND_RULES) break
                    val entries = expandedRule.optJSONArray("domain")?.length()
                        ?: expandedRule.optJSONArray("ip")?.length() ?: 0
                    if (entries > blockEntryBudget) continue
                    blockEntryBudget -= entries
                    rules.put(expandedRule)
                    backendRuleCount++
                }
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

    /**
     * Turns a provider block rule into one or more canonical app-owned block
     * rules. Provider rules are untrusted; only `type=field` rules targeting a
     * block outbound are accepted, and scope matchers we do not understand are
     * dropped entirely.
     *
     * `geosite:NAME` entries are expanded from the bundled Xray geosite data
     * into explicit `domain:`/`full:`/`keyword:`/`regexp:` matchers, because
     * the Xray runtime cannot locate `geosite.dat` on Android. Anything that
     * cannot be expanded is dropped rather than passed through.
     */
    private fun sanitizeBlockRule(
        rule: JSONObject,
        geosite: GeositeIndex?,
    ): List<JSONObject>? {
        if (rule.optString("type", "field") != "field") return null
        if (rule.optString("outboundTag") !in blockTags) return null
        // Reject rules with scope matchers we do not understand. Dropping a
        // port/source scope would silently widen a block rule.
        if (rule.keys().asSequence().any { it !in blockRuleKeys }) return null
        if (rule.has("domain") && rule.optJSONArray("domain") == null) return null
        if (rule.has("ip") && rule.optJSONArray("ip") == null) return null

        val out = ArrayList<JSONObject>()
        val rawDomains = rule.optJSONArray("domain")
        if (rawDomains != null) {
            val literals = JSONArray()
            val seen = HashSet<String>()
            for (i in 0 until minOf(rawDomains.length(), MAX_RULE_ENTRIES)) {
                val raw = rawDomains.opt(i) as? String ?: continue
                val item = raw.trim()
                if (item.startsWith("geosite:")) {
                    // Expand the site list into explicit matchers; chunk if
                    // it ever exceeds one rule's entry budget.
                    val code = item.substringAfter(':').substringBefore('@')
                    val entries = geosite?.domainsFor(code) ?: continue
                    var chunk = JSONArray()
                    for (entry in entries) {
                        if (chunk.length() >= MAX_RULE_ENTRIES) {
                            out.add(blockRule(chunk, null))
                            chunk = JSONArray()
                        }
                        chunk.put(entry)
                    }
                    if (chunk.length() > 0) out.add(blockRule(chunk, null))
                    continue
                }
                val normalized = normalizeBlockDomain(item) ?: continue
                if (seen.add(normalized)) literals.put(normalized)
            }
            if (literals.length() > 0) out.add(blockRule(literals, null))
        }

        val ips = sanitizeBlockIps(rule.optJSONArray("ip"))
        if (ips.length() > 0) out.add(blockRule(null, ips))
        return out.ifEmpty { null }
    }

    private fun blockRule(domains: JSONArray?, ips: JSONArray?): JSONObject =
        JSONObject().apply {
            put("type", "field")
            if (domains != null && domains.length() > 0) put("domain", domains)
            if (ips != null && ips.length() > 0) put("ip", ips)
            // All block tags are rewritten to the canonical block outbound.
            put("outboundTag", "block")
        }

    private fun normalizeBlockDomain(value: String): String? {
        if (value.isEmpty() || value.length > 253) return null
        if (value.any { it.isWhitespace() }) return null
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
    /**
     * Minimal reader for the v2fly/Xray `geosite.dat` protobuf (GeoSiteList).
     * Only the domain matchers of a single site code are needed, and only
     * when a provider rule references it, so parsing is done lazily on demand.
     *
     * Wire format: GeoSiteList { repeated GeoSite entry = 1; }
     *               GeoSite { string code = 1; repeated Domain domain = 2; }
     *               Domain { Type type = 1; string value = 2; }
     * Type: 0 = plain (substring), 1 = regex, 2 = root domain, 3 = full.
     */
    internal class GeositeIndex private constructor(private val sites: Map<String, List<String>>) {
        fun domainsFor(code: String): List<String>? = sites[code.uppercase(Locale.ROOT)]

        companion object {
            fun load(path: String?): GeositeIndex? {
                if (path == null) return null
                return try {
                    val file = File(path)
                    if (!file.isFile || file.length() > 16L * 1024 * 1024) return null
                    parse(file.readBytes())
                } catch (_: Exception) {
                    null
                }
            }

            /** Parses the whole list up front; a site with no domains is omitted. */
            internal fun parse(bytes: ByteArray): GeositeIndex? {
                val sites = HashMap<String, List<String>>()
                var pos = 0
                while (pos < bytes.size) {
                    val tag = readVarint(bytes, pos) ?: return null
                    pos = tag.second
                    val fieldNumber = tag.first ushr 3
                    val wireType = tag.first and 7
                    if (wireType != 2) {
                        pos = skipField(bytes, pos, wireType) ?: return null
                        continue
                    }
                    val len = readVarint(bytes, pos) ?: return null
                    pos = len.second
                    val end = pos + len.first
                    if (end > bytes.size) return null
                    if (fieldNumber == 1) {
                        parseSite(bytes, pos, end)?.let { (code, domains) ->
                            if (domains.isNotEmpty()) sites[code] = domains
                        }
                    }
                    pos = end
                }
                return GeositeIndex(sites)
            }

            private fun parseSite(bytes: ByteArray, start: Int, end: Int): Pair<String, List<String>>? {
                var code: String? = null
                val domains = ArrayList<String>()
                var pos = start
                while (pos < end) {
                    val tag = readVarint(bytes, pos) ?: return null
                    pos = tag.second
                    val fieldNumber = tag.first ushr 3
                    val wireType = tag.first and 7
                    if (wireType != 2) {
                        pos = skipField(bytes, pos, wireType) ?: return null
                        continue
                    }
                    val len = readVarint(bytes, pos) ?: return null
                    pos = len.second
                    val itemEnd = pos + len.first
                    if (itemEnd > end) return null
                    when (fieldNumber) {
                        1 -> code = String(bytes, pos, itemEnd - pos, Charsets.UTF_8)
                        2 -> parseDomain(bytes, pos, itemEnd)?.let { domains.add(it) }
                    }
                    pos = itemEnd
                }
                val siteCode = code ?: return null
                return siteCode to domains
            }

            private fun parseDomain(bytes: ByteArray, start: Int, end: Int): String? {
                var type = 0
                var value: String? = null
                var pos = start
                while (pos < end) {
                    val tag = readVarint(bytes, pos) ?: return null
                    pos = tag.second
                    val fieldNumber = tag.first ushr 3
                    val wireType = tag.first and 7
                    when {
                        fieldNumber == 1 && wireType == 0 -> {
                            val v = readVarint(bytes, pos) ?: return null
                            type = v.first
                            pos = v.second
                        }
                        fieldNumber == 2 && wireType == 2 -> {
                            val len = readVarint(bytes, pos) ?: return null
                            pos = len.second
                            val itemEnd = pos + len.first.toInt()
                            if (itemEnd > end) return null
                            value = String(bytes, pos, itemEnd - pos, Charsets.UTF_8)
                            pos = itemEnd
                        }
                        else -> pos = skipField(bytes, pos, wireType) ?: return null
                    }
                }
                val v = value ?: return null
                if (v.isEmpty() || v.length > 512) return null
                val prefix = when (type) {
                    0 -> "keyword:"
                    1 -> "regexp:"
                    2 -> "domain:"
                    3 -> "full:"
                    else -> return null
                }
                return prefix + v
            }

            private fun readVarint(bytes: ByteArray, start: Int): Pair<Int, Int>? {
                var result = 0
                var shift = 0
                var pos = start
                while (pos < bytes.size && shift < 35) {
                    val b = bytes[pos++].toInt() and 0xff
                    result = result or ((b and 0x7f) shl shift)
                    if ((b and 0x80) == 0) return result to pos
                    shift += 7
                }
                return null
            }

            private fun skipField(bytes: ByteArray, start: Int, wireType: Int): Int? {
                return when (wireType) {
                    0 -> readVarint(bytes, start)?.second
                    1 -> if (start + 8 <= bytes.size) start + 8 else null
                    2 -> {
                        val len = readVarint(bytes, start) ?: return null
                        val next = len.second + len.first
                        if (next in 0..bytes.size) next else null
                    }
                    5 -> if (start + 4 <= bytes.size) start + 4 else null
                    else -> null
                }
            }
        }
    }
}
