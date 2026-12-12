package com.magpie.mobilemonitor

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import androidx.work.*
import java.text.NumberFormat
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.concurrent.TimeUnit
import org.json.JSONObject

class MagpieWidgetProvider : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) {
            enqueueRefresh(context)
        }
    }
    override fun onEnabled(context: Context) {
        val constraints = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
        val job = PeriodicWorkRequestBuilder<WidgetWorker>(15, TimeUnit.MINUTES).setConstraints(constraints).build()
        WorkManager.getInstance(context).enqueueUniquePeriodicWork("magpie-widgets", ExistingPeriodicWorkPolicy.KEEP, job)
        enqueueRefresh(context)
    }
    override fun onDisabled(context: Context) {
        WorkManager.getInstance(context).cancelUniqueWork("magpie-widgets")
        WorkManager.getInstance(context).cancelUniqueWork("magpie-widgets-refresh")
    }
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val store = WidgetStore(context)
        ids.forEach { store.ensureDefaultBinding(it); render(context, it, store) }
        enqueueRefresh(context)
    }
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        val store = WidgetStore(context)
        store.ensureDefaultBinding(id)
        render(context, id, store)
    }
    override fun onDeleted(context: Context, ids: IntArray) {
        val edit = WidgetStore(context).preferences.edit()
        ids.forEach { edit.remove("widget.$it") }; edit.apply()
    }
    companion object {
        internal const val ACTION_REFRESH = "com.magpie.mobilemonitor.ACTION_REFRESH_WIDGETS"
        internal val templates = linkedMapOf("status" to "网关状态", "browser" to "浏览器连接", "routes" to "路由", "tokens" to "Token", "quota" to "额度")
        internal fun enqueueRefresh(context: Context) {
            val constraints = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
            val request = OneTimeWorkRequestBuilder<WidgetWorker>().setConstraints(constraints).build()
            WorkManager.getInstance(context).enqueueUniqueWork("magpie-widgets-refresh", ExistingWorkPolicy.KEEP, request)
        }
        internal fun render(context: Context, widget: Int, store: WidgetStore = WidgetStore(context)) {
            val manager = AppWidgetManager.getInstance(context)
            val height = store.heightDp(widget)
            manager.updateAppWidget(widget, viewsFor(context, widget, store, height, Instant.now()))
        }

        internal fun viewsFor(
            context: Context, widget: Int, store: WidgetStore, height: Int, now: Instant,
            configuration: JSONObject? = null, preview: Boolean = false,
        ): RemoteViews {
            val view = RemoteViews(context.packageName, R.layout.magpie_widget)
            val config = configuration ?: store.ensureDefaultBinding(widget)
            val id = config.optString("id")
            val kind = config.optString("template", "routes")
            val period = config.optString("period", "today")
            val account = store.catalog.optJSONObject(id)
            val s = store.snapshots(id)
            val route = s.optJSONObject("route")
            val window = s.optJSONObject("windows")?.optJSONObject(config.optString("window"))
            val reading = s.optJSONObject("periods")?.optJSONObject(period)
            val widgetPreferences = store.widgetPreferences()
            val configuredHere = widgetPreferences.optBoolean("configured") && widgetPreferences.optJSONObject("followed")?.has(id) == true
            val followedQuotaMode = kind == "quota" && account != null && (configuredHere || config.str("window") == null)
            val followedQuotaRows = if (followedQuotaMode) followedQuotaRows(s, id, widgetPreferences) else emptyList()
            val quotaItemLimit = if (followedQuotaMode) minOf(
                widgetPreferences.optInt("maxQuotaItems", 5).coerceIn(1, 5),
                widgetQuotaItemCapacity(height, context.resources.configuration.fontScale),
            ) else 0
            val today = s.optJSONObject("periods")?.optJSONObject("today")
            val routeTime = s.str("routeObservedAt")
            val activeCount = s.optInt("activeCount").coerceAtLeast(0)
            val routeStartedAt = route?.str("startedAt")?.let { raw ->
                runCatching { Instant.parse(raw) }.getOrNull()
            }
            val at = when(kind) { "tokens" -> reading?.str("at"); "quota" -> s.str("quotaObservedAt"); else -> routeTime }
            val observed = runCatching { Instant.parse(at) }.getOrNull()
            val stale = observed != null && Duration.between(observed, now).toMinutes() >= 15
            val activeRoute = kind == "routes" && account != null && activeCount > 0 &&
                observed != null && !stale && route?.str("phase") !in listOf("done", "dropped")
            val showStations = activeRoute && height >= 118 * context.resources.configuration.fontScale
            val value = if (account == null) "请选择网关" else when(kind) {
                "browser" -> "远端未提供"
                "routes" -> route?.str("provider") ?: when {
                    activeCount > 0 -> "$activeCount 个请求处理中"
                    routeTime != null -> "现在空闲"
                    else -> "等待读数"
                }
                "tokens" -> reading?.takeUnless { it.isNull("tokens") }?.let { NumberFormat.getIntegerInstance().format(it.getLong("tokens")) } ?: "—"
                "quota" -> if (followedQuotaMode) "关注额度" else window?.str("display") ?: window?.takeUnless { it.isNull("remainingPercent") }?.let { widgetQuotaPercent(it.getDouble("remainingPercent")) } ?: "暂无读数"
                else -> if (routeTime == null) "等待读数" else if (stale) "待更新" else "已连接"
            }
            val detail = when(kind) {
                "browser" -> "打开连接诊断"
                "routes" -> listOfNotNull(
                    if (activeRoute) null else route?.str("agent"),
                    route?.str("model"),
                    if (route?.optBoolean("fallback") == true) "已回退" else when (route?.str("phase")) {
                        "started" -> "等待路由"
                        "attempt" -> "请求中"
                        "responding" -> "响应中"
                        "attempt_done" -> "尝试结束"
                        else -> null
                    },
                    if (activeCount > 1) "还有 " + (activeCount - 1) + " 个请求" else null,
                ).joinToString(" · ")
                "tokens" -> listOfNotNull(
                    reading?.takeUnless { it.isNull("input") }?.let { "输入 ${NumberFormat.getIntegerInstance().format(it.getLong("input"))}" },
                    reading?.takeUnless { it.isNull("output") }?.let { "输出 ${NumberFormat.getIntegerInstance().format(it.getLong("output"))}" },
                    reading?.takeUnless { it.isNull("cache") }?.let { "缓存 ${NumberFormat.getIntegerInstance().format(it.getLong("cache"))}" },
                    if (s.isNull("settledTokens")) null else "最近 ${NumberFormat.getIntegerInstance().format(s.optLong("settledTokens"))}",
                ).joinToString(" · ").ifEmpty { if(period == "7d") "近七天 · 已结算" else "今天 · 已结算" }
                "quota" -> listOfNotNull(
                    window?.str("name"),
                    window?.str("windowName"),
                    window?.str("resetAt")?.let { iso ->
                        runCatching { "重置 " + widgetResetCountdown(now, Instant.parse(iso)) }.getOrNull()
                    },
                    window?.str("sourceAt")?.let { iso ->
                        runCatching { "上游读取 " + stamp.format(Instant.parse(iso)) }.getOrNull()
                    },
                ).joinToString(" · ")
                else -> listOfNotNull(
                    if (activeCount > 0) activeCount.toString() + " 个请求处理中"
                    else if (routeTime != null) "现在空闲" else "打开监控",
                    today?.takeUnless { it.isNull("tokens") }?.let { "今日 Token ${NumberFormat.getIntegerInstance().format(it.getLong("tokens"))}" },
                ).joinToString(" · ")
            }
            val title = if (activeRoute && !showStations) {
                listOfNotNull(route?.str("agent"), route?.str("provider")).joinToString(" → ").ifEmpty { value }
            } else listOfNotNull(account?.str("name"), templates[kind]).joinToString("  /  ")
            view.setTextViewText(R.id.widget_title, title)
            view.setTextViewText(R.id.widget_value, value)
            view.setTextViewText(R.id.widget_detail, if(account != null) detail else "打开 Magpie 选择网关")
            view.setTextViewText(R.id.widget_time, if (observed == null) "尚无快照" else (if(stale) "上次读数  " else "更新于  ") + stamp.format(observed))
            view.setViewVisibility(R.id.widget_detail, if (height >= 85 && !followedQuotaMode) View.VISIBLE else View.GONE)
            val showElapsed = activeRoute && routeStartedAt != null && height >= 85
            view.setViewVisibility(R.id.widget_elapsed, if (showElapsed) View.VISIBLE else View.GONE)
            if (showElapsed) {
                val elapsed = Duration.between(routeStartedAt, now).toMillis().coerceAtLeast(0)
                view.setChronometer(
                    R.id.widget_elapsed,
                    SystemClock.elapsedRealtime() - elapsed,
                    "已运行 %s",
                    true,
                )
            }
            // Launchers may reapply these actions to a view previously used by a different template.
            val fly = activeRoute && !preview && android.animation.ValueAnimator.areAnimatorsEnabled()
            val density = context.resources.displayMetrics.density
            val side = (14 * density).toInt()
            val inset = if (activeRoute && height < 150) (6 * density).toInt() else side
            view.setViewPadding(R.id.widget_root, side, inset, side, inset)
            view.setViewVisibility(R.id.widget_route_stage, if (activeRoute) View.VISIBLE else View.GONE)
            view.setViewVisibility(R.id.widget_flight, if (fly) View.VISIBLE else View.GONE)
            view.setViewVisibility(R.id.widget_flight_still, if (activeRoute && !fly) View.VISIBLE else View.GONE)
            view.setViewVisibility(R.id.widget_route_labels, if (showStations) View.VISIBLE else View.GONE)
            view.setTextViewText(R.id.widget_route_agent, route?.str("agent") ?: "Agent")
            view.setTextViewText(R.id.widget_route_provider, route?.str("provider") ?: "等待上游")
            view.setTextViewText(R.id.widget_route_time, observed?.let { "更新于 " + stamp.format(it).takeLast(5) })
            view.setViewVisibility(R.id.widget_route_time, if (showStations) View.VISIBLE else View.GONE)
            view.setInt(R.id.widget_detail, "setMaxLines", if (activeRoute) 1 else 2)
            view.setViewVisibility(R.id.widget_value, if (followedQuotaMode || activeRoute) View.GONE else View.VISIBLE)
            view.setViewVisibility(R.id.widget_time, if (!activeRoute && (!followedQuotaMode || height >= 95)) View.VISIBLE else View.GONE)
            if (followedQuotaMode) {
                view.setViewVisibility(R.id.widget_detail, View.GONE)
                view.setViewVisibility(R.id.widget_elapsed, View.GONE)
                view.removeAllViews(R.id.widget_quota_list)
                val visibleRows = followedQuotaRows.take(quotaItemLimit)
                if (visibleRows.isEmpty()) {
                    val followed = widgetPreferences.optJSONObject("followed")?.optJSONArray(id)
                    val hasFollowing = followed != null && (0 until followed.length()).any {
                        followed.optString(it).isNotBlank()
                    }
                    view.setViewVisibility(R.id.widget_quota_list, View.GONE)
                    view.setTextViewText(
                        R.id.widget_quota_empty,
                        if (hasFollowing) "关注的额度暂无读数" else "在 Magpie 中关注额度",
                    )
                    view.setViewVisibility(R.id.widget_quota_empty, View.VISIBLE)
                } else {
                    view.setViewVisibility(R.id.widget_quota_empty, View.GONE)
                    view.setViewVisibility(R.id.widget_quota_list, View.VISIBLE)
                    for (row in visibleRows) {
                        val rowView = RemoteViews(context.packageName, R.layout.widget_quota_item)
                        rowView.setTextViewText(R.id.widget_quota_label, row.label)
                        rowView.setTextViewText(R.id.widget_quota_remaining, row.remaining)
                        view.addView(R.id.widget_quota_list, rowView)
                    }
                }
            } else {
                view.setViewVisibility(R.id.widget_quota_list, View.GONE)
                view.setViewVisibility(R.id.widget_quota_empty, View.GONE)
            }
            if (!preview) {
                val uri = Uri.Builder().scheme("magpie-monitor").authority("widget").appendPath(id)
                    .appendQueryParameter("template", kind).appendQueryParameter("period", period).build()
                val intent = Intent(context, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(uri)
                    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                view.setOnClickPendingIntent(R.id.widget_root, PendingIntent.getActivity(context, widget, intent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
                val refreshIntent = Intent(context, MagpieWidgetProvider::class.java).setAction(ACTION_REFRESH)
                val refreshPending = PendingIntent.getBroadcast(context, widget, refreshIntent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                view.setOnClickPendingIntent(R.id.widget_time, refreshPending)
                view.setOnClickPendingIntent(R.id.widget_route_time, refreshPending)
            }
            return view
        }
        private data class QuotaItem(val provider: String, val label: String, val remaining: String, val percent: Double?, val key: String)

        // Filter by watched *account* first. Of the accounts the user actually
        // follows, one lowest window represents each provider on the desktop.
        private fun followedQuotaRows(snapshot: JSONObject, id: String, preferences: JSONObject): List<QuotaItem> {
            val followed = preferences.optJSONObject("followed")?.optJSONArray(id) ?: return emptyList()
            val accounts = (0 until followed.length()).mapNotNull { followed.optString(it).takeIf(String::isNotBlank) }.toSet()
            if (accounts.isEmpty()) return emptyList()
            val windows = snapshot.optJSONObject("windows") ?: return emptyList()
            val order = compareBy<QuotaItem>({ it.percent ?: Double.POSITIVE_INFINITY }, { it.label }, { it.key })
            val strictest = mutableMapOf<String, QuotaItem>()
            for (key in windows.keys()) {
                val window = windows.optJSONObject(key) ?: continue
                if (window.str("supplierKey") !in accounts) continue
                val provider = window.str("provider") ?: window.str("name") ?: continue
                val label = listOfNotNull(window.str("name") ?: provider, window.str("windowName")).joinToString(" · ")
                val percent = (window.opt("remainingPercent") as? Number)?.toDouble()?.takeIf { it.isFinite() }
                val remaining = window.str("display") ?: percent?.let(::widgetQuotaPercent) ?: "暂无读数"
                val item = QuotaItem(provider, label, remaining, percent, key)
                val previous = strictest[provider]
                if (previous == null || order.compare(item, previous) < 0) strictest[provider] = item
            }
            return strictest.values.sortedWith(order)
        }

        private val stamp = DateTimeFormatter.ofPattern("MM-dd HH:mm").withZone(ZoneId.systemDefault())
    }
}

internal fun widgetQuotaPercent(remaining: Double): String {
    // Dart's round() sends halfway values away from zero.
    val rounded = if (remaining < 0) -Math.round(-remaining) else Math.round(remaining)
    return "$rounded%"
}

internal fun widgetQuotaItemCapacity(height: Int, fontScale: Float = 1f): Int {
    val scale = fontScale.coerceAtLeast(1f)
    val fixed = 28 + kotlin.math.ceil(14 * scale).toInt() + if (height >= 95) kotlin.math.ceil(17 * scale).toInt() else 0
    val row = maxOf(22, kotlin.math.ceil(16 * scale).toInt())
    return ((height - fixed) / row).coerceIn(1, 5)
}

internal fun widgetResetCountdown(now: Instant, resetAt: Instant): String {
    val seconds = Duration.between(now, resetAt).seconds
    if (seconds <= 0) return "即将重置"
    val days = seconds / 86400
    val hours = seconds % 86400 / 3600
    val minutes = seconds % 3600 / 60
    return when {
        days > 0 -> "${days}天${hours}小时"
        hours > 0 -> "${hours}小时${minutes}分"
        else -> "${minutes.coerceAtLeast(1)}分"
    }
}

internal fun JSONObject.str(key: String): String? = if (isNull(key)) null else optString(key).takeIf { it.isNotBlank() }
