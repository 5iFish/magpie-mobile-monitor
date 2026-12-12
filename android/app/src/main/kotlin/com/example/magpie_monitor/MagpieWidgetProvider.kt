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
import java.util.Locale
import java.util.concurrent.TimeUnit
import kotlin.math.ceil
import kotlin.math.roundToInt
import org.json.JSONObject

internal enum class WidgetSizeTier(val code: String) {
    SMALL("small"),
    MEDIUM("medium"),
    LARGE("large"),
}

internal fun widgetSizeTier(widthDp: Int, heightDp: Int): WidgetSizeTier = when {
    heightDp >= 220 -> WidgetSizeTier.LARGE
    widthDp >= 220 -> WidgetSizeTier.MEDIUM
    else -> WidgetSizeTier.SMALL
}

open class MagpieWidgetProvider : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) {
            val store = WidgetStore(context)
            store.setRefreshing(true)
            store.redraw()
            ensurePeriodicRefresh(context)
            enqueueRefresh(context, immediate = true)
        }
    }

    override fun onEnabled(context: Context) {
        ensurePeriodicRefresh(context)
        enqueueRefresh(context, immediate = false)
        WidgetLiveService.syncState(context)
    }

    override fun onDisabled(context: Context) {
        if (WidgetStore(context).widgets().isNotEmpty()) return
        WorkManager.getInstance(context).cancelUniqueWork("magpie-widgets")
        WorkManager.getInstance(context).cancelUniqueWork("magpie-widgets-refresh")
        WidgetLiveService.syncState(context)
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val store = WidgetStore(context)
        ids.forEach { store.ensureDefaultBinding(it); render(context, it, store) }
        ensurePeriodicRefresh(context)
        enqueueRefresh(context, immediate = false)
        WidgetLiveService.syncState(context)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        val store = WidgetStore(context)
        store.ensureDefaultBinding(id)
        render(context, id, store)
        ensurePeriodicRefresh(context)
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        val store = WidgetStore(context)
        val edit = store.preferences.edit()
        ids.forEach { edit.remove("widget.$it") }; edit.apply()
        WidgetLiveService.syncState(context)
    }

    companion object {
        internal const val ACTION_REFRESH = "com.magpie.mobilemonitor.ACTION_REFRESH_WIDGETS"
        internal val templates = linkedMapOf(
            "overview" to "综合监控",
            "routes" to "路由",
            "status" to "网关状态",
            "tokens" to "Token",
            "quota" to "额度",
            "browser" to "浏览器连接",
        )

        internal fun ensurePeriodicRefresh(context: Context) {
            val constraints = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
            val job = PeriodicWorkRequestBuilder<WidgetWorker>(15, TimeUnit.MINUTES).setConstraints(constraints).build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork("magpie-widgets", ExistingPeriodicWorkPolicy.KEEP, job)
        }

        internal fun enqueueRefresh(context: Context, immediate: Boolean = false) {
            val constraints = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
            val builder = OneTimeWorkRequestBuilder<WidgetWorker>().setConstraints(constraints)
            if (immediate) {
                builder.setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
            }
            WorkManager.getInstance(context).enqueueUniqueWork(
                "magpie-widgets-refresh",
                if (immediate) ExistingWorkPolicy.REPLACE else ExistingWorkPolicy.KEEP,
                builder.build(),
            )
        }

        internal fun render(context: Context, widget: Int, store: WidgetStore = WidgetStore(context)) {
            val manager = AppWidgetManager.getInstance(context)
            val height = store.heightDp(widget)
            val width = store.widthDp(widget)
            manager.updateAppWidget(widget, viewsFor(context, widget, store, height, Instant.now(), width = width))
        }

        internal fun viewsFor(
            context: Context,
            widget: Int,
            store: WidgetStore,
            height: Int,
            now: Instant,
            configuration: JSONObject? = null,
            preview: Boolean = false,
            width: Int = store.widthDp(widget),
        ): RemoteViews {
            val view = RemoteViews(context.packageName, R.layout.magpie_widget)
            val config = configuration ?: store.ensureDefaultBinding(widget)
            val id = config.optString("id")
            val requestedKind = config.optString("template", store.defaultTemplateFor(widget))
            val period = config.optString("period", "today")
            val account = store.catalog.optJSONObject(id)
            val s = store.snapshots(id)
            val route = s.optJSONObject("route")
            val window = s.optJSONObject("windows")?.optJSONObject(config.optString("window"))
            val reading = s.optJSONObject("periods")?.optJSONObject(period)
            val today = s.optJSONObject("periods")?.optJSONObject("today")
            val widgetPreferences = store.widgetPreferences()
            val fontScale = context.resources.configuration.fontScale
            val tier = widgetSizeTier(width, height)

            val routeTime = s.str("routeObservedAt")
            val activeCount = s.optInt("activeCount").coerceAtLeast(0)
            val routeStartedAt = route?.str("startedAt")?.let { raw ->
                runCatching { Instant.parse(raw) }.getOrNull()
            }
            val latestObserved = listOfNotNull(routeTime, reading?.str("at"), today?.str("at"), s.str("quotaObservedAt"))
                .mapNotNull { raw -> runCatching { Instant.parse(raw) }.getOrNull() }
                .maxOrNull()
            val routeObserved = runCatching { Instant.parse(routeTime) }.getOrNull()
            val routeStale = routeObserved != null && Duration.between(routeObserved, now).toMinutes() >= 15
            val hasActiveRoute = account != null && activeCount > 0 &&
                routeObserved != null && !routeStale && route?.str("phase") !in listOf("done", "dropped")

            val wideOverviewMode = requestedKind == "overview" && account != null && tier == WidgetSizeTier.MEDIUM
            val largeOverviewMode = requestedKind == "overview" && account != null && tier == WidgetSizeTier.LARGE
            // If an overview widget is shrunk down to 2x2 Small, collapse gracefully to a single-focus card.
            val kind = if (requestedKind == "overview" && !wideOverviewMode && !largeOverviewMode) {
                if (hasActiveRoute) "routes" else "tokens"
            } else {
                requestedKind
            }

            val configuredHere = widgetPreferences.optBoolean("configured") &&
                widgetPreferences.optJSONObject("followed")?.has(id) == true
            val followedQuotaMode = kind == "quota" && account != null && (configuredHere || config.str("window") == null)
            val needsFollowedQuotas = followedQuotaMode || wideOverviewMode || largeOverviewMode
            val followedQuotaRows = if (needsFollowedQuotas) followedQuotaRows(s, id, widgetPreferences) else emptyList()
            val hasFollowing = widgetPreferences.optJSONObject("followed")?.optJSONArray(id)?.let { array ->
                (0 until array.length()).any { array.optString(it).isNotBlank() }
            } == true
            val emptyFollowPrompt = if (hasFollowing) "关注的额度暂无读数" else "在 Magpie 中关注额度"

            val observed = when (kind) {
                "overview" -> latestObserved
                "tokens" -> reading?.str("at")?.let { runCatching { Instant.parse(it) }.getOrNull() }
                "quota" -> s.str("quotaObservedAt")?.let { runCatching { Instant.parse(it) }.getOrNull() }
                else -> routeObserved
            }
            val stale = observed != null && Duration.between(observed, now).toMinutes() >= 15
            val activeRoute = (kind == "routes" || wideOverviewMode || largeOverviewMode) && hasActiveRoute
            val showStations = kind == "routes" && activeRoute && height >= 118 * fontScale
            val fly = activeRoute && !preview && android.animation.ValueAnimator.areAnimatorsEnabled()

            val tokensNumber = (if (kind == "overview") today else reading)
                ?.takeUnless { it.isNull("tokens") }
                ?.let { formatWidgetTokens(it.getLong("tokens")) } ?: "—"
            val periodStats = if (kind == "overview") today else reading
            val tokenMeta = listOfNotNull(
                periodStats?.takeUnless { it.isNull("calls") }?.let { "${it.getLong("calls")} 次请求" },
                periodStats?.takeUnless { it.isNull("input") }?.let { "入 ${formatWidgetTokens(it.getLong("input"))}" },
                periodStats?.takeUnless { it.isNull("output") }?.let { "出 ${formatWidgetTokens(it.getLong("output"))}" },
                periodStats?.takeUnless { it.isNull("cache") }?.let { "缓存 ${formatWidgetTokens(it.getLong("cache"))}" },
            ).joinToString(" · ").ifEmpty {
                if (s.isNull("settledTokens")) "已结算用量"
                else "最近 ${NumberFormat.getIntegerInstance().format(s.optLong("settledTokens"))}"
            }

            val routeDetail = listOfNotNull(
                if (activeRoute) null else route?.str("agent"),
                route?.str("model"),
                if (route?.optBoolean("fallback") == true) "已回退" else when (route?.str("phase")) {
                    "started" -> "等待路由"
                    "attempt" -> "请求中"
                    "responding" -> "响应中"
                    "attempt_done" -> "尝试结束"
                    else -> null
                },
                if (activeCount > 1) "还有 ${activeCount - 1} 个请求" else null,
            ).joinToString(" · ")

            val value = if (account == null) "请选择网关" else when (kind) {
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

            val detail = when (kind) {
                "browser" -> "打开连接诊断"
                "routes", "overview" -> routeDetail
                "tokens" -> listOfNotNull(
                    reading?.takeUnless { it.isNull("input") }?.let { "输入 ${NumberFormat.getIntegerInstance().format(it.getLong("input"))}" },
                    reading?.takeUnless { it.isNull("output") }?.let { "输出 ${NumberFormat.getIntegerInstance().format(it.getLong("output"))}" },
                    reading?.takeUnless { it.isNull("cache") }?.let { "缓存 ${NumberFormat.getIntegerInstance().format(it.getLong("cache"))}" },
                    if (s.isNull("settledTokens")) null else "最近 ${NumberFormat.getIntegerInstance().format(s.optLong("settledTokens"))}",
                ).joinToString(" · ").ifEmpty { if (period == "7d") "近七天 · 已结算" else "今天 · 已结算" }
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
                    if (activeCount > 0) "$activeCount 个请求处理中"
                    else if (routeTime != null) "现在空闲" else "打开监控",
                    today?.takeUnless { it.isNull("tokens") }?.let { "今日 Token ${NumberFormat.getIntegerInstance().format(it.getLong("tokens"))}" },
                ).joinToString(" · ")
            }

            val title = when {
                wideOverviewMode || largeOverviewMode -> {
                    val statusTag = when {
                        activeRoute -> "$activeCount 个请求处理中"
                        routeTime == null -> "等待读数"
                        stale -> "待更新"
                        else -> "空闲"
                    }
                    listOfNotNull(account?.str("name"), statusTag).joinToString(" · ")
                }
                kind == "routes" && activeRoute && !showStations ->
                    listOfNotNull(route?.str("agent"), route?.str("provider")).joinToString(" → ").ifEmpty { value }
                else -> listOfNotNull(account?.str("name"), templates[kind]).joinToString("  /  ")
            }

            val density = context.resources.displayMetrics.density
            val side = ((if (tier == WidgetSizeTier.SMALL) 12 else 14) * density).toInt()
            val inset = if (kind == "routes" && activeRoute && height < 150) (6 * density).toInt() else side
            view.setViewPadding(R.id.widget_root, side, inset, side, inset)

            view.setTextViewText(R.id.widget_title, title)
            view.setTextViewText(R.id.widget_value, value)
            view.setTextViewText(R.id.widget_detail, if (account != null) detail else "打开 Magpie 选择网关")
            val refreshing = !preview && store.isRefreshing(now.toEpochMilli())
            view.setTextViewText(
                R.id.widget_time,
                when {
                    refreshing -> "刷新中…"
                    observed == null -> "尚无快照"
                    else -> (if (stale) "上次读数  " else "更新于  ") + stamp.format(observed)
                },
            )
            view.setViewVisibility(
                R.id.widget_refresh_btn,
                if (!preview && account != null && height >= 100) View.VISIBLE else View.GONE,
            )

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

            // Reset all composite & single-focus sections cleanly for RemoteViews.reapply safety.
            val userMaxQuota = widgetPreferences.optInt("maxQuotaItems", 5).coerceIn(1, 5)
            view.removeAllViews(R.id.widget_wide_quota_list)
            view.removeAllViews(R.id.widget_quota_list)

            // 1) Medium 2x4 dual-column overview
            view.setViewVisibility(R.id.widget_wide_overview, if (wideOverviewMode) View.VISIBLE else View.GONE)
            if (wideOverviewMode) {
                view.setViewVisibility(R.id.widget_wide_route_stage, if (activeRoute) View.VISIBLE else View.GONE)
                view.setViewVisibility(R.id.widget_wide_flight, if (activeRoute && fly) View.VISIBLE else View.GONE)
                view.setViewVisibility(R.id.widget_wide_flight_still, if (activeRoute && !fly) View.VISIBLE else View.GONE)
                view.setTextViewText(R.id.widget_wide_route_agent, route?.str("agent") ?: "Agent")
                view.setTextViewText(R.id.widget_wide_route_provider, route?.str("provider") ?: "等待上游")
                view.setTextViewText(
                    R.id.widget_wide_route_detail,
                    listOfNotNull(routeDetail.takeIf { it.isNotBlank() }, "今日 $tokensNumber").joinToString(" · "),
                )

                view.setViewVisibility(R.id.widget_wide_idle_box, if (!activeRoute) View.VISIBLE else View.GONE)
                view.setTextViewText(R.id.widget_wide_tokens_label, "今日 Token")
                view.setTextViewText(R.id.widget_wide_tokens_value, tokensNumber)
                view.setTextViewText(R.id.widget_wide_tokens_meta, tokenMeta)

                val wideCap = minOf(userMaxQuota, widgetOverviewQuotaCapacity(WidgetSizeTier.MEDIUM, activeRoute, height, fontScale))
                val wideRows = followedQuotaRows.take(wideCap)
                val extraCount = (followedQuotaRows.size - wideRows.size).coerceAtLeast(0)
                view.setTextViewText(
                    R.id.widget_wide_quota_header,
                    if (extraCount > 0) "关注额度 (+$extraCount)" else "关注额度",
                )
                if (wideRows.isEmpty()) {
                    view.setViewVisibility(R.id.widget_wide_quota_list, View.GONE)
                    view.setTextViewText(
                        R.id.widget_wide_quota_empty,
                        if (hasFollowing) emptyFollowPrompt else "点此关注订阅额度 →",
                    )
                    view.setViewVisibility(R.id.widget_wide_quota_empty, View.VISIBLE)
                } else {
                    view.setViewVisibility(R.id.widget_wide_quota_empty, View.GONE)
                    view.setViewVisibility(R.id.widget_wide_quota_list, View.VISIBLE)
                    for (row in wideRows) {
                        view.addView(R.id.widget_wide_quota_list, quotaRowView(context, row, now, showReset = false))
                    }
                }
            } else {
                view.setViewVisibility(R.id.widget_wide_route_stage, View.GONE)
                view.setViewVisibility(R.id.widget_wide_flight, View.GONE)
                view.setViewVisibility(R.id.widget_wide_flight_still, View.GONE)
                view.setViewVisibility(R.id.widget_wide_idle_box, View.GONE)
                view.setViewVisibility(R.id.widget_wide_quota_list, View.GONE)
                view.setViewVisibility(R.id.widget_wide_quota_empty, View.GONE)
            }

            // 2) Single-focus value & Route stage (shared by routes template & 4x4 overview)
            val showMainStage = !wideOverviewMode && ((kind == "routes" && activeRoute) || (largeOverviewMode && activeRoute))
            view.setViewVisibility(R.id.widget_route_stage, if (showMainStage) View.VISIBLE else View.GONE)
            view.setViewVisibility(R.id.widget_flight, if (showMainStage && fly) View.VISIBLE else View.GONE)
            view.setViewVisibility(R.id.widget_flight_still, if (showMainStage && !fly) View.VISIBLE else View.GONE)
            view.setViewVisibility(R.id.widget_route_labels, if (showMainStage && (showStations || largeOverviewMode)) View.VISIBLE else View.GONE)
            view.setTextViewText(R.id.widget_route_agent, route?.str("agent") ?: "Agent")
            view.setTextViewText(R.id.widget_route_provider, route?.str("provider") ?: "等待上游")
            view.setTextViewText(
                R.id.widget_route_time,
                if (refreshing) "刷新中…" else observed?.let { "更新于 " + stamp.format(it).takeLast(5) },
            )
            view.setViewVisibility(R.id.widget_route_time, if (!wideOverviewMode && !largeOverviewMode && showStations) View.VISIBLE else View.GONE)

            view.setViewVisibility(
                R.id.widget_value,
                if (wideOverviewMode || largeOverviewMode || followedQuotaMode || (kind == "routes" && activeRoute)) View.GONE else View.VISIBLE,
            )
            view.setInt(R.id.widget_detail, "setMaxLines", if (activeRoute) 1 else 2)
            view.setViewVisibility(
                R.id.widget_detail,
                if (!wideOverviewMode && !followedQuotaMode && ((largeOverviewMode && activeRoute) || (!largeOverviewMode && height >= 85))) View.VISIBLE else View.GONE,
            )

            // 3) 4x4 Large overview panels (idle banner + token summary + quota heading)
            view.setViewVisibility(R.id.widget_large_idle_bar, if (largeOverviewMode && !activeRoute) View.VISIBLE else View.GONE)
            if (largeOverviewMode && !activeRoute) {
                view.setTextViewText(
                    R.id.widget_large_idle_bar,
                    if (routeTime == null) "等待路由快照 · 点击打开监控" else "现在空闲 · 点击查看最近路由",
                )
            }
            view.setViewVisibility(R.id.widget_large_tokens_bar, if (largeOverviewMode) View.VISIBLE else View.GONE)
            if (largeOverviewMode) {
                view.setTextViewText(R.id.widget_large_tokens_label, "今日 Token")
                view.setTextViewText(R.id.widget_large_tokens_value, tokensNumber)
                view.setTextViewText(R.id.widget_large_tokens_meta, tokenMeta)
            }
            view.setViewVisibility(R.id.widget_large_quota_header, if (largeOverviewMode) View.VISIBLE else View.GONE)
            if (largeOverviewMode) {
                view.setTextViewText(
                    R.id.widget_large_quota_count,
                    if (followedQuotaRows.isEmpty()) "去关注 →" else "${followedQuotaRows.size} 家",
                )
            }

            // 4) Vertical quota list (used by quota template AND 4x4 overview)
            if (followedQuotaMode || largeOverviewMode) {
                val capacity = if (largeOverviewMode) {
                    minOf(userMaxQuota, widgetOverviewQuotaCapacity(WidgetSizeTier.LARGE, activeRoute, height, fontScale))
                } else {
                    minOf(userMaxQuota, widgetQuotaItemCapacity(height, fontScale))
                }
                val visibleRows = followedQuotaRows.take(capacity)
                if (visibleRows.isEmpty()) {
                    view.setViewVisibility(R.id.widget_quota_list, View.GONE)
                    view.setTextViewText(
                        R.id.widget_quota_empty,
                        if (largeOverviewMode && !hasFollowing) "点此关注订阅额度 →" else emptyFollowPrompt,
                    )
                    view.setViewVisibility(R.id.widget_quota_empty, View.VISIBLE)
                } else {
                    view.setViewVisibility(R.id.widget_quota_empty, View.GONE)
                    view.setViewVisibility(R.id.widget_quota_list, View.VISIBLE)
                    val showReset = largeOverviewMode || tier != WidgetSizeTier.SMALL
                    for (row in visibleRows) {
                        view.addView(R.id.widget_quota_list, quotaRowView(context, row, now, showReset = showReset))
                    }
                }
            } else {
                view.setViewVisibility(R.id.widget_quota_list, View.GONE)
                view.setViewVisibility(R.id.widget_quota_empty, View.GONE)
            }

            // 5) Footer timestamp
            val showFooterTime = when {
                wideOverviewMode || largeOverviewMode -> true
                kind == "routes" && activeRoute -> false
                followedQuotaMode -> height >= 95
                else -> true
            }
            view.setViewVisibility(R.id.widget_time, if (showFooterTime) View.VISIBLE else View.GONE)

            // 6) Zone-specific deep links & refresh broadcast (disabled in editor previews)
            if (!preview) {
                val rootTemplate = if (wideOverviewMode || largeOverviewMode) "overview" else kind
                view.setOnClickPendingIntent(R.id.widget_root, deepLinkPending(context, widget, 0, id, template = rootTemplate, period = period))
                val routesPending = deepLinkPending(context, widget, 1, id, template = "routes", period = period)
                val tokensPending = deepLinkPending(context, widget, 2, id, template = "tokens", period = period)
                val quotaPending = deepLinkPending(context, widget, 3, id, template = "quota", period = period)
                val followsPending = deepLinkPending(context, widget, 4, id, action = "follows")

                if (wideOverviewMode) {
                    view.setOnClickPendingIntent(R.id.widget_wide_left, if (activeRoute) routesPending else tokensPending)
                    view.setOnClickPendingIntent(R.id.widget_wide_right, if (followedQuotaRows.isEmpty() && !hasFollowing) followsPending else quotaPending)
                    view.setOnClickPendingIntent(R.id.widget_wide_quota_empty, followsPending)
                }
                if (largeOverviewMode) {
                    view.setOnClickPendingIntent(R.id.widget_route_stage, routesPending)
                    view.setOnClickPendingIntent(R.id.widget_large_idle_bar, routesPending)
                    view.setOnClickPendingIntent(R.id.widget_large_tokens_bar, tokensPending)
                    view.setOnClickPendingIntent(R.id.widget_large_quota_header, if (followedQuotaRows.isEmpty() && !hasFollowing) followsPending else quotaPending)
                    view.setOnClickPendingIntent(R.id.widget_quota_list, quotaPending)
                    view.setOnClickPendingIntent(R.id.widget_quota_empty, followsPending)
                } else if (followedQuotaMode && followedQuotaRows.isEmpty() && !hasFollowing) {
                    view.setOnClickPendingIntent(R.id.widget_quota_empty, followsPending)
                }

                val refreshIntent = Intent(context, MagpieWidgetProvider::class.java).setAction(ACTION_REFRESH)
                val refreshPending = PendingIntent.getBroadcast(
                    context,
                    widget * 10 + 5,
                    refreshIntent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                )
                view.setOnClickPendingIntent(R.id.widget_time, refreshPending)
                view.setOnClickPendingIntent(R.id.widget_route_time, refreshPending)
                view.setOnClickPendingIntent(R.id.widget_refresh_btn, refreshPending)
            }
            return view
        }

        private fun deepLinkPending(
            context: Context,
            widget: Int,
            slot: Int,
            gatewayId: String,
            template: String? = null,
            period: String? = null,
            action: String? = null,
        ): PendingIntent {
            val builder = Uri.Builder().scheme("magpie-monitor").authority("widget").appendPath(gatewayId)
            if (template != null) builder.appendQueryParameter("template", template)
            if (period != null) builder.appendQueryParameter("period", period)
            if (action != null) builder.appendQueryParameter("action", action)
            val intent = Intent(context, MainActivity::class.java)
                .setAction(Intent.ACTION_VIEW)
                .setData(builder.build())
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            return PendingIntent.getActivity(
                context,
                widget * 10 + slot,
                intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }

        private fun quotaRowView(
            context: Context,
            row: QuotaItem,
            now: Instant,
            showReset: Boolean,
        ): RemoteViews {
            val rowView = RemoteViews(context.packageName, R.layout.widget_quota_item)
            rowView.setTextViewText(R.id.widget_quota_label, row.label)
            rowView.setTextViewText(R.id.widget_quota_remaining, row.remaining)
            val resetText = if (showReset && row.resetAt != null) widgetResetCountdown(now, row.resetAt) else null
            rowView.setTextViewText(R.id.widget_quota_reset, resetText.orEmpty())
            rowView.setViewVisibility(R.id.widget_quota_reset, if (resetText != null) View.VISIBLE else View.GONE)
            val pct = row.percent
            if (pct != null && !row.unlimited) {
                val progress = pct.roundToInt().coerceIn(0, 100)
                val danger = pct <= 5.0
                val warn = !danger && pct <= 20.0
                rowView.setViewVisibility(R.id.widget_quota_bar_wrap, View.VISIBLE)
                rowView.setViewVisibility(R.id.widget_quota_bar_normal, if (!warn && !danger) View.VISIBLE else View.GONE)
                rowView.setViewVisibility(R.id.widget_quota_bar_warn, if (warn) View.VISIBLE else View.GONE)
                rowView.setViewVisibility(R.id.widget_quota_bar_danger, if (danger) View.VISIBLE else View.GONE)
                rowView.setProgressBar(R.id.widget_quota_bar_normal, 100, progress, false)
                rowView.setProgressBar(R.id.widget_quota_bar_warn, 100, progress, false)
                rowView.setProgressBar(R.id.widget_quota_bar_danger, 100, progress, false)
                rowView.setTextColor(
                    R.id.widget_quota_remaining,
                    context.getColor(
                        when {
                            danger -> R.color.widget_danger
                            warn -> R.color.widget_warn
                            else -> R.color.widget_ink
                        },
                    ),
                )
            } else {
                rowView.setViewVisibility(R.id.widget_quota_bar_wrap, View.GONE)
                rowView.setTextColor(R.id.widget_quota_remaining, context.getColor(R.color.widget_muted))
            }
            return rowView
        }

        private data class QuotaItem(
            val provider: String,
            val label: String,
            val remaining: String,
            val percent: Double?,
            val key: String,
            val resetAt: Instant?,
            val unlimited: Boolean,
        )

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
                val display = window.str("display")
                val unlimited = display == "不限量"
                val remaining = display ?: percent?.let(::widgetQuotaPercent) ?: "暂无读数"
                val resetAt = window.str("resetAt")?.let { raw -> runCatching { Instant.parse(raw) }.getOrNull() }
                val item = QuotaItem(provider, label, remaining, percent, key, resetAt, unlimited)
                val previous = strictest[provider]
                if (previous == null || order.compare(item, previous) < 0) strictest[provider] = item
            }
            return strictest.values.sortedWith(order)
        }

        private val stamp = DateTimeFormatter.ofPattern("MM-dd HH:mm").withZone(ZoneId.systemDefault())
    }
}

class MagpieWidgetSmallProvider : MagpieWidgetProvider()

class MagpieWidgetLargeProvider : MagpieWidgetProvider()

internal fun formatWidgetTokens(value: Long): String {
    if (value < 1_000_000L) return NumberFormat.getIntegerInstance().format(value)
    val millions = value / 1_000_000.0
    return if (millions >= 10.0) String.format(Locale.US, "%.1fM", millions) else String.format(Locale.US, "%.2fM", millions)
}

internal fun widgetQuotaPercent(remaining: Double): String {
    // Dart's round() sends halfway values away from zero.
    val rounded = if (remaining < 0) -Math.round(-remaining) else Math.round(remaining)
    return "$rounded%"
}

internal fun widgetQuotaItemCapacity(height: Int, fontScale: Float = 1f): Int {
    val scale = fontScale.coerceAtLeast(1f)
    val fixed = 28 + ceil(14 * scale).toInt() + if (height >= 95) ceil(17 * scale).toInt() else 0
    val row = maxOf(22, ceil(16 * scale).toInt())
    return ((height - fixed) / row).coerceIn(1, 5)
}

internal fun widgetOverviewQuotaCapacity(
    tier: WidgetSizeTier,
    activeRoute: Boolean,
    height: Int,
    fontScale: Float = 1f,
): Int {
    val scale = fontScale.coerceAtLeast(1f)
    val row = maxOf(26, ceil(22 * scale).toInt())
    return when (tier) {
        WidgetSizeTier.SMALL -> 1
        WidgetSizeTier.MEDIUM -> {
            val fixed = 28 + ceil(32 * scale).toInt()
            ((height - fixed) / row).coerceIn(1, 3)
        }
        WidgetSizeTier.LARGE -> {
            val topBudget = if (activeRoute) 186 else 132
            val fixed = topBudget + ceil(24 * scale).toInt()
            ((height - fixed) / row).coerceIn(2, 5)
        }
    }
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
