package com.magpie.mobilemonitor

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress
import java.net.URI
import java.net.URL
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.time.Instant
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

internal data class GatewayRecord(
    val id: String,
    val name: String,
    val address: String,
    val secretReference: String,
    val secretVersion: Int,
)

internal object NativeWidgetRefresher {
    private const val DB_FILE_NAME = "magpie_monitor.db"
    private const val MIN_SCHEMA_VERSION = 2
    private const val RESET_V1_MIGRATION_KEY = "migration.v2.reset_widget_snapshots"
    private const val REQUEST_TIMEOUT_MS = 7_000
    private val EMAIL_REGEX = Regex("""[^\s·<>]+@[^\s·<>]+""")
    private val IPV4_LITERAL = Regex("""^\d{1,3}(?:\.\d{1,3}){3}$""")
    private val SCHEME_PREFIX = Regex("""^[a-zA-Z][a-zA-Z0-9+.-]*://""")

    fun canUseNativeRefresh(context: Context): Boolean {
        val dbFile = context.getDatabasePath(DB_FILE_NAME)
        if (!dbFile.exists() || dbFile.length() == 0L) return false
        return runCatching {
            SQLiteDatabase.openDatabase(dbFile.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
                if (db.version < MIN_SCHEMA_VERSION) return@use false
                db.rawQuery(
                    "SELECT 1 FROM app_settings WHERE key = ? LIMIT 1",
                    arrayOf(RESET_V1_MIGRATION_KEY),
                ).use { cursor ->
                    !cursor.moveToFirst()
                }
            }
        }.getOrDefault(false)
    }

    fun readBoundGateways(context: Context, store: WidgetStore): List<GatewayRecord> {
        val boundIds = store.boundGatewayIds().toSet()
        if (boundIds.isEmpty()) return emptyList()
        val dbFile = context.getDatabasePath(DB_FILE_NAME)
        if (!dbFile.exists() || dbFile.length() == 0L) return emptyList()
        val result = mutableListOf<GatewayRecord>()
        runCatching {
            SQLiteDatabase.openDatabase(dbFile.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
                db.rawQuery(
                    "SELECT id, name, address, secret_reference, secret_version FROM remote_instances ORDER BY position ASC",
                    null,
                ).use { cursor ->
                    while (cursor.moveToNext()) {
                        val id = cursor.getString(0) ?: continue
                        if (id !in boundIds) continue
                        val catalogVersion = store.catalog.optJSONObject(id)?.optInt("version")
                        val secretVersion = cursor.getInt(4)
                        if (catalogVersion != null && catalogVersion != secretVersion) continue
                        result += GatewayRecord(
                            id = id,
                            name = cursor.getString(1).orEmpty(),
                            address = cursor.getString(2).orEmpty(),
                            secretReference = cursor.getString(3).orEmpty(),
                            secretVersion = secretVersion,
                        )
                    }
                }
            }
        }
        return result
    }

    suspend fun refreshBoundGateways(context: Context, store: WidgetStore): Boolean =
        withContext(Dispatchers.IO) {
            val gateways = readBoundGateways(context, store)
            if (gateways.isEmpty()) return@withContext true
            val secrets = SecureStorage(context)
            val outcomes = coroutineScope {
                gateways.map { gateway ->
                    async { refreshGateway(store, secrets, gateway, includeRoute = true) }
                }.awaitAll()
            }
            outcomes.any { it }
        }

    suspend fun refreshGateway(
        store: WidgetStore,
        secrets: SecureStorage,
        gateway: GatewayRecord,
        includeRoute: Boolean = true,
    ): Boolean = withContext(Dispatchers.IO) {
        val secret = if (gateway.secretReference.isEmpty()) {
            null
        } else {
            runCatching { secrets.readSecret(gateway.secretReference) }.getOrNull()
        }
        val base = runCatching { gatewayBaseUri(gateway.address) }.getOrNull() ?: return@withContext false

        val (routeResult, todayResult, weekResult, quotasResult) = coroutineScope {
            val routeJob = if (includeRoute) {
                async {
                    val body = httpGet(endpointUri(base, "/v1/magpie/route-events/snapshot"), secret)
                    body?.let { runCatching { JSONObject(it) to Instant.now() }.getOrNull() }
                }
            } else {
                null
            }
            val todayJob = async {
                val body = httpGet(endpointUri(base, "/v1/magpie/usage?period=today"), secret)
                body?.let { runCatching { JSONObject(it) to Instant.now() }.getOrNull() }
            }
            val weekJob = async {
                val body = httpGet(endpointUri(base, "/v1/magpie/usage?period=7d"), secret)
                body?.let { runCatching { JSONObject(it) to Instant.now() }.getOrNull() }
            }
            val quotaJob = async {
                val body = httpGet(endpointUri(base, "/v1/magpie/quotas?kept=1"), secret)
                body?.let { runCatching { parseQuotasArray(it) to Instant.now() }.getOrNull() }
            }
            Quad(routeJob?.await(), todayJob.await(), weekJob.await(), quotaJob.await())
        }

        if (routeResult == null && todayResult == null && weekResult == null && quotasResult == null) {
            return@withContext false
        }

        val saved = store.updateSnapshotAtomic(gateway.id, gateway.secretVersion) { previous ->
            mergeGatewaySnapshot(
                previous = previous,
                gateway = gateway,
                routeSnapshot = routeResult?.first,
                routeObservedAt = routeResult?.second,
                todaySummary = todayResult?.first,
                todayObservedAt = todayResult?.second,
                weekSummary = weekResult?.first,
                weekObservedAt = weekResult?.second,
                quotasArray = quotasResult?.first,
                quotaObservedAt = quotasResult?.second,
            )
        }
        saved
    }

    internal fun applyRouteState(
        store: WidgetStore,
        gateway: GatewayRecord,
        activeCount: Int,
        activeRoute: JSONObject?,
        observedAt: Instant,
    ): Boolean = store.updateSnapshotAtomic(gateway.id, gateway.secretVersion) { previous ->
        val next = previous?.let { JSONObject(it.toString()) } ?: JSONObject()
        next.put("schemaVersion", 1)
        next.put("instanceId", gateway.id)
        next.put("name", maskLabel(gateway.name))
        next.put("activeCount", activeCount.coerceAtLeast(0))
        if (activeRoute != null) {
            next.put("route", sanitizeRouteSummary(activeRoute))
        } else {
            next.put("route", JSONObject.NULL)
        }
        next.put("routeObservedAt", observedAt.toString())
        if (!next.has("period")) next.put("period", "today")
        if (!next.has("windows")) next.put("windows", JSONObject())
        if (!next.has("periods")) next.put("periods", JSONObject())
        next
    }

    internal fun httpGet(uri: URI, bearer: String?): String? {
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(uri.toString()).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                instanceFollowRedirects = false
                connectTimeout = REQUEST_TIMEOUT_MS
                readTimeout = REQUEST_TIMEOUT_MS
                setRequestProperty("Accept", "application/json")
                if (!bearer.isNullOrEmpty()) {
                    setRequestProperty("Authorization", "Bearer $bearer")
                }
            }
            val code = connection.responseCode
            if (code !in 200..299) return null
            BufferedReader(InputStreamReader(connection.inputStream, StandardCharsets.UTF_8)).use { it.readText() }
        } catch (_: Exception) {
            null
        } finally {
            connection?.disconnect()
        }
    }

    internal fun openSseConnection(uri: URI, bearer: String?, readTimeoutMs: Int = 45_000): HttpURLConnection {
        return (URL(uri.toString()).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            instanceFollowRedirects = false
            connectTimeout = REQUEST_TIMEOUT_MS
            readTimeout = readTimeoutMs
            useCaches = false
            setRequestProperty("Accept", "text/event-stream")
            setRequestProperty("Cache-Control", "no-cache")
            if (!bearer.isNullOrEmpty()) {
                setRequestProperty("Authorization", "Bearer $bearer")
            }
        }
    }

    internal fun mergeGatewaySnapshot(
        previous: JSONObject?,
        gateway: GatewayRecord,
        routeSnapshot: JSONObject?,
        routeObservedAt: Instant?,
        todaySummary: JSONObject?,
        todayObservedAt: Instant?,
        weekSummary: JSONObject?,
        weekObservedAt: Instant?,
        quotasArray: JSONArray?,
        quotaObservedAt: Instant?,
    ): JSONObject {
        val old = previous?.takeIf { it.optString("instanceId") == gateway.id }
        val result = old?.let { JSONObject(it.toString()) } ?: JSONObject()
        result.put("schemaVersion", 1)
        result.put("instanceId", gateway.id)
        result.put("name", maskLabel(gateway.name))
        if (!result.has("period")) result.put("period", "today")

        if (routeSnapshot != null && routeObservedAt != null && isCurrent(routeObservedAt, parseInstant(old?.str("routeObservedAt")))) {
            val routes = routeSnapshot.optJSONArray("routes")
            val activeCount = if (routeSnapshot.has("active") && !routeSnapshot.isNull("active")) {
                routeSnapshot.optInt("active", routes?.length() ?: 0).coerceAtLeast(0)
            } else {
                routes?.length() ?: 0
            }
            result.put("activeCount", activeCount)
            val firstRoute = routes?.takeIf { it.length() > 0 }?.optJSONObject(0)
            if (firstRoute != null) {
                result.put("route", sanitizeRouteSummary(firstRoute))
            } else {
                result.put("route", JSONObject.NULL)
            }
            result.put("routeObservedAt", routeObservedAt.toString())
        } else if (!result.has("activeCount")) {
            result.put("activeCount", 0)
        }

        val periods = old?.optJSONObject("periods")?.let { JSONObject(it.toString()) } ?: JSONObject()
        fun applyPeriod(key: String, summary: JSONObject?, at: Instant?) {
            if (summary == null || at == null) return
            val existingAt = parseInstant(periods.optJSONObject(key)?.str("at"))
            if (!isCurrent(at, existingAt)) return
            val input = summary.optLong("input", 0L).coerceAtLeast(0L)
            val output = summary.optLong("output", 0L).coerceAtLeast(0L)
            val cacheRead = summary.optLong("cache_read", 0L).coerceAtLeast(0L)
            val cacheWrite = summary.optLong("cache_write", 0L).coerceAtLeast(0L)
            val cache = cacheRead + cacheWrite
            val total = input + output + cache
            val calls = summary.optLong("calls", 0L).coerceAtLeast(0L)
            periods.put(
                key,
                JSONObject()
                    .put("tokens", total)
                    .put("calls", calls)
                    .put("at", at.toString())
                    .put("input", input)
                    .put("output", output)
                    .put("cache", cache),
            )
            if (key == "today" || !result.has("allTokens")) {
                result.put("allTokens", total)
                result.put("period", key)
                result.put("usageObservedAt", at.toString())
            }
        }
        applyPeriod("today", todaySummary, todayObservedAt)
        applyPeriod("7d", weekSummary, weekObservedAt)
        result.put("periods", periods)

        if (quotasArray != null && quotaObservedAt != null && isCurrent(quotaObservedAt, parseInstant(old?.str("quotaObservedAt")))) {
            val windows = buildWindowSummaries(gateway.id, quotasArray)
            result.put("windows", windows)
            result.put("quotaObservedAt", quotaObservedAt.toString())
            val firstKey = windows.keys().asSequence().firstOrNull()
            if (firstKey == null) {
                result.put("quota", JSONObject.NULL)
            } else {
                val legacy = JSONObject(windows.getJSONObject(firstKey).toString())
                legacy.remove("supplierKey")
                legacy.remove("groupName")
                result.put("quota", legacy)
            }
        } else if (!result.has("windows")) {
            result.put("windows", JSONObject())
        }

        return result
    }

    internal fun sanitizeRouteSummary(activity: JSONObject): JSONObject {
        val summary = JSONObject()
        summary.put("agent", maskLabel(activity.optString("agent")))
        activity.str("provider")?.let { summary.put("provider", maskLabel(it)) } ?: summary.put("provider", JSONObject.NULL)
        activity.str("model")?.let { summary.put("model", maskLabel(it)) } ?: summary.put("model", JSONObject.NULL)
        summary.put("phase", activity.optString("phase", "started"))
        val started = activity.str("time") ?: activity.str("startedAt")
        parseInstant(started)?.let { summary.put("startedAt", it.toString()) }
        if (activity.has("status") && !activity.isNull("status")) {
            val status = activity.optInt("status", -1)
            if (status >= 0) summary.put("status", status)
        }
        summary.put("fallback", activity.optBoolean("fallback", false))
        return summary
    }

    private fun parseQuotasArray(raw: String): JSONArray? {
        val trimmed = raw.trim()
        if (trimmed.startsWith("[")) return JSONArray(trimmed)
        val obj = JSONObject(trimmed)
        return obj.optJSONArray("data")
    }

    internal fun buildWindowSummaries(gatewayId: String, quotas: JSONArray): JSONObject {
        val result = JSONObject()
        for (i in 0 until quotas.length()) {
            val providerObj = quotas.optJSONObject(i) ?: continue
            val provider = providerObj.optString("provider", "")
            val name = providerObj.optString("name", "")
            val account = providerObj.str("user")
                ?: providerObj.str("seat")
                ?: providerObj.str("alias")
                ?: name
            val from = providerObj.optString("from", "")
            val kind = providerObj.optString("kind", "")
            val sourceAt = parseInstant(providerObj.str("asOf")) ?: parseInstant(providerObj.str("readAt"))
            val supplierKey = supplierIdentity(gatewayId, provider, kind, from, account)
            val windows = providerObj.optJSONArray("windows") ?: continue
            for (j in 0 until windows.length()) {
                val w = windows.optJSONObject(j) ?: continue
                val windowName = w.optString("name", "")
                val lane = w.optString("lane", "")
                val key = windowKey(gatewayId, provider, kind, from, account, windowName, lane)
                val unlimited = w.optBoolean("unlimited", false)
                val textOnly = w.optBoolean("text", false)
                val hasNotRead = w.has("notReadSince") && !w.isNull("notReadSince")
                val hasBalance = w.has("balance") && !w.isNull("balance")
                val remaining = if (!hasNotRead && !textOnly && !hasBalance && w.has("remaining") && !w.isNull("remaining")) {
                    (w.opt("remaining") as? Number)?.toDouble()?.takeIf { it.isFinite() }
                } else {
                    null
                }
                val display = if (unlimited) "不限量" else w.str("display")?.let(::maskLabel)
                val resetAt = parseInstant(w.str("resetsAt"))
                val entry = JSONObject()
                    .put("provider", maskLabel(provider))
                    .put("name", maskLabel(if (name == account) provider else name))
                    .put("windowName", maskLabel(windowName))
                    .put("supplierKey", supplierKey)
                    .put("remainingPercent", remaining ?: JSONObject.NULL)
                    .put("display", display ?: JSONObject.NULL)
                    .put("resetAt", resetAt?.toString() ?: JSONObject.NULL)
                if (!textOnly && lane.isEmpty()) {
                    safeQuotaGroup(w.opt("pool") as? String)?.let { entry.put("groupName", it) }
                }
                if (sourceAt != null) {
                    entry.put("sourceAt", sourceAt.toString())
                }
                result.put(key, entry)
            }
        }
        return result
    }

    internal fun gatewayBaseUri(address: String): URI {
        val input = address.trim()
        require(input.isNotEmpty()) { "Empty gateway address" }
        val hasScheme = SCHEME_PREFIX.containsMatchIn(input)
        var uri = URI(if (hasScheme) input else "http://$input")
        val scheme = uri.scheme?.lowercase()
        require(scheme == "http" || scheme == "https") { "Unsupported scheme" }
        val host = uri.host
        require(!host.isNullOrEmpty() && uri.userInfo == null) { "Invalid host or userInfo" }
        require(uri.rawQuery == null && uri.rawFragment == null) { "Query or fragment not allowed" }
        if (!hasScheme && !isLocalHost(host)) {
            uri = URI("https://$input")
        }
        val segments = uri.rawPath.orEmpty().split('/').filter { it.isNotEmpty() }.toMutableList()
        if (segments.isEmpty() || segments.last() != "v1") {
            segments.add("v1")
        }
        val path = "/" + segments.joinToString("/")
        return URI("${uri.scheme!!.lowercase()}://${uri.rawAuthority}$path")
    }

    internal fun endpointUri(base: URI, endpoint: String): URI {
        val parsed = URI(endpoint)
        require(parsed.scheme == null && parsed.rawAuthority == null && parsed.rawFragment == null)
        val endpointSegments = parsed.rawPath.orEmpty().split('/').filter { it.isNotEmpty() }.toMutableList()
        if (endpointSegments.isNotEmpty() && endpointSegments.first() == "v1") {
            endpointSegments.removeAt(0)
        }
        val baseSegments = base.rawPath.orEmpty().split('/').filter { it.isNotEmpty() }
        val fullPath = "/" + (baseSegments + endpointSegments).joinToString("/")
        val query = parsed.rawQuery?.let { "?$it" }.orEmpty()
        return URI("${base.scheme}://${base.rawAuthority}$fullPath$query")
    }

    private fun isLocalHost(host: String): Boolean {
        val bare = host.removePrefix("[").removeSuffix("]").lowercase().removeSuffix(".")
        if (bare == "localhost" || bare.endsWith(".local") || bare.endsWith(".home.arpa")) return true
        if (!IPV4_LITERAL.matches(bare) && !bare.contains(':')) return false
        val addr = runCatching { InetAddress.getByName(bare) }.getOrNull() ?: return false
        if (addr.isLoopbackAddress || addr.isLinkLocalAddress) return true
        val bytes = addr.address
        if (addr is Inet6Address && bytes.size == 16) {
            return (bytes[0].toInt() and 0xfe) == 0xfc
        }
        if (addr is Inet4Address && bytes.size == 4) {
            val b0 = bytes[0].toInt() and 0xff
            val b1 = bytes[1].toInt() and 0xff
            return b0 == 10 ||
                (b0 == 192 && b1 == 168) ||
                (b0 == 172 && b1 in 16..31) ||
                (b0 == 100 && b1 in 64..127)
        }
        return false
    }

    internal fun supplierIdentity(
        gatewayId: String,
        provider: String,
        kind: String,
        from: String,
        account: String,
    ): String = sha256Hex(
        canonicalJsonStringArray(
            listOf(gatewayId.trim(), provider.trim(), kind.trim(), from.trim(), account.trim()),
        ),
    )

    internal fun windowKey(
        gatewayId: String,
        provider: String,
        kind: String,
        from: String,
        account: String,
        windowName: String,
        lane: String,
    ): String = sha256Hex(
        canonicalJsonStringArray(
            listOf(gatewayId, provider, kind, from, account, windowName, lane),
        ),
    )

    // Matches Dart's jsonEncode(List<String>) byte-for-byte without escaping '/'.
    internal fun canonicalJsonStringArray(items: List<String>): String {
        val sb = StringBuilder("[")
        items.forEachIndexed { index, item ->
            if (index > 0) sb.append(',')
            sb.append('"')
            for (ch in item) {
                when (ch) {
                    '"' -> sb.append("\\\"")
                    '\\' -> sb.append("\\\\")
                    '\b' -> sb.append("\\b")
                    '\u000C' -> sb.append("\\f")
                    '\n' -> sb.append("\\n")
                    '\r' -> sb.append("\\r")
                    '\t' -> sb.append("\\t")
                    else -> if (ch.code < 0x20) {
                        sb.append(String.format(java.util.Locale.US, "\\u%04x", ch.code))
                    } else {
                        sb.append(ch)
                    }
                }
            }
            sb.append('"')
        }
        sb.append(']')
        return sb.toString()
    }

    private fun sha256Hex(input: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(input.toByteArray(StandardCharsets.UTF_8))
        val out = StringBuilder(digest.size * 2)
        for (byte in digest) {
            out.append(HEX[(byte.toInt() ushr 4) and 0x0f])
            out.append(HEX[byte.toInt() and 0x0f])
        }
        return out.toString()
    }

    private val HEX = charArrayOf('0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f')

    private fun maskLabel(value: String): String = EMAIL_REGEX.replace(value, "账户")

    // 与 Dart 的 safeQuotaPool 同步，仅保留可展示的额度池名称。
    private fun safeQuotaGroup(value: String?): String? {
        val group = value?.trim()?.takeIf { it.codePointCount(0, it.length) in 1..80 } ?: return null
        if (group.equals("Claude/Codex", ignoreCase = true)) return group
        if (!QUOTA_GROUP_LABEL.matches(group) || QUOTA_GROUP_HOST.matches(group) || QUOTA_GROUP_SECRET.containsMatchIn(group)) {
            return null
        }
        return group
    }

    private val QUOTA_GROUP_LABEL = Regex("""[\p{L}\p{M}\p{N} _&().+-]+""")
    private val QUOTA_GROUP_HOST = Regex("""(?:[\w-]+\.)+[a-z]{2,}|(?:\d{1,3}\.){3}\d{1,3}""", RegexOption.IGNORE_CASE)
    private val QUOTA_GROUP_SECRET = Regex(
        """(?:sk|ghp|gho|ghu|ghs|github_pat|xox[baprs]|AIza|AKIA|ASIA|bearer|token|secret|password|api[_-]?key)[_-]?[A-Za-z0-9_-]{8,}""",
        RegexOption.IGNORE_CASE,
    )

    private fun parseInstant(raw: String?): Instant? =
        raw?.let { runCatching { Instant.parse(it) }.getOrNull() }

    private fun isCurrent(next: Instant, last: Instant?): Boolean =
        last == null || !next.isBefore(last)

    private data class Quad<A, B, C, D>(val first: A, val second: B, val third: C, val fourth: D)
}
