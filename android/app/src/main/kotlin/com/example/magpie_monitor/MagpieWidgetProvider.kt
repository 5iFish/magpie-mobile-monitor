package com.magpie.mobilemonitor

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.util.TypedValue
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

internal fun widgetAxisDp(portrait: Boolean, minVal: Int, maxVal: Int, isWidth: Boolean): Int {
    // Android AppWidgetManager stores portrait dimensions in (MIN_WIDTH, MAX_HEIGHT)
    // and landscape dimensions in (MAX_WIDTH, MIN_HEIGHT).
    val primary = if (isWidth) {
        if (portrait) minVal else maxVal
    } else {
        if (portrait) maxVal else minVal
    }
    val fallback = if (isWidth) {
        if (portrait) maxVal else minVal
    } else {
        if (portrait) minVal else maxVal
    }
    return when {
        primary > 0 -> primary
        fallback > 0 -> fallback
        else -> 0
    }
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
            val appearance = WidgetAppearance.from(config)
            val foregroundColor = appearance.color?.let(::widgetAppearanceForeground)
            if (appearance.color != null || appearance.alpha < 1f) {
                view.setInt(R.id.widget_root, "setBackgroundColor", Color.TRANSPARENT)
                view.setViewVisibility(R.id.widget_background_layer, View.VISIBLE)
                view.setImageViewBitmap(
                    R.id.widget_background_layer,
                    widgetBackgroundBitmap(
                        context.resources.displayMetrics.density,
                        width,
                        height,
                        appearance.color ?: context.getColor(R.color.widget_paper),
                        appearance.alpha,
                    ),
                )
            } else {
                view.setInt(R.id.widget_root, "setBackgroundResource", R.drawable.widget_background)
                view.setViewVisibility(R.id.widget_background_layer, View.GONE)
            }
            for (panelId in listOf(R.id.widget_large_tokens_bar, R.id.widget_large_idle_bar, R.id.widget_wide_quota_empty)) {
                if (foregroundColor != null) {
                    view.setInt(
                        panelId,
                        "setBackgroundResource",
                        if (foregroundColor == 0xFF000000.toInt()) R.drawable.widget_panel_bg_on_light
                        else R.drawable.widget_panel_bg_on_dark,
                    )
                } else {
                    view.setInt(panelId, "setBackgroundResource", R.drawable.widget_panel_bg)
                }
            }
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
            val compactQuota = wideOverviewMode || width < 220 * fontScale.coerceAtLeast(1f)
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
                    listOfNotNull(account.str("name"), statusTag).joinToString(" · ")
                }
                kind == "routes" && activeRoute && !showStations ->
                    listOfNotNull(route?.str("agent"), route?.str("provider")).joinToString(" → ").ifEmpty { value }
                else -> listOfNotNull(account?.str("name"), templates[kind]).joinToString("  /  ")
            }

            val density = context.resources.displayMetrics.density
            val side = ((if (tier == WidgetSizeTier.SMALL) 12 else 14) * density).toInt()
            val inset = when {
                kind == "routes" && activeRoute && height < 150 -> (6 * density).toInt()
                wideOverviewMode -> (8 * density).toInt()
                largeOverviewMode -> ((if (height >= 360) 12 else 8) * density).toInt()
                followedQuotaMode && height < 150 -> (6 * density).toInt()
                else -> side
            }
            view.setViewPadding(R.id.widget_content, side, inset, side, inset)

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
                view.setTextViewText(R.id.widget_wide_route_provider, WidgetProviderIcon.label(route?.str("provider")))
                setProviderPathOverlay(context, view, R.id.widget_wide_route_provider_path_overlay, route?.str("provider"), activeRoute, foregroundColor)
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
                        view.addView(R.id.widget_wide_quota_list, compactQuotaRowView(context, row, foregroundColor))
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
            if (showMainStage) {
                val contentWidthDp = (width - if (tier == WidgetSizeTier.SMALL) 24 else 28).coerceAtLeast(80)
                val canvasHeightDp = widgetRouteCanvasHeightDp(
                    widthDp = contentWidthDp,
                    heightDp = height,
                    largeOverview = largeOverviewMode,
                    showStations = showStations,
                )
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    view.setViewLayoutHeight(R.id.widget_route_canvas, canvasHeightDp.toFloat(), TypedValue.COMPLEX_UNIT_DIP)
                }
            }
            if (wideOverviewMode && activeRoute && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val leftWidthDp = (((width - 28 - 11).coerceAtLeast(100)) * 0.4f).roundToInt()
                val wideCanvasHeightDp = widgetRouteCanvasHeightDp(
                    widthDp = leftWidthDp,
                    heightDp = height,
                    largeOverview = false,
                    showStations = true,
                ).coerceIn(36, 56)
                view.setViewLayoutHeight(R.id.widget_wide_route_canvas, wideCanvasHeightDp.toFloat(), TypedValue.COMPLEX_UNIT_DIP)
            }
            view.setViewVisibility(R.id.widget_flight, if (showMainStage && fly) View.VISIBLE else View.GONE)
            view.setViewVisibility(R.id.widget_flight_still, if (showMainStage && !fly) View.VISIBLE else View.GONE)
            view.setViewVisibility(R.id.widget_route_labels, if (showMainStage && (showStations || largeOverviewMode)) View.VISIBLE else View.GONE)
            view.setTextViewText(R.id.widget_route_agent, route?.str("agent") ?: "Agent")
            view.setTextViewText(R.id.widget_route_provider, WidgetProviderIcon.label(route?.str("provider")))
            setProviderPathOverlay(context, view, R.id.widget_route_provider_path_overlay, route?.str("provider"), showMainStage, foregroundColor)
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
            val distributeLargeVerticalSpace = largeOverviewMode && height >= 360
            view.setViewVisibility(
                R.id.widget_large_spacer_top,
                if (distributeLargeVerticalSpace) View.VISIBLE else View.GONE,
            )
            view.setViewVisibility(
                R.id.widget_large_spacer_mid,
                if (distributeLargeVerticalSpace) View.VISIBLE else View.GONE,
            )
            view.setViewVisibility(
                R.id.widget_large_spacer_quota,
                if (distributeLargeVerticalSpace) View.VISIBLE else View.GONE,
            )
            view.setViewVisibility(
                R.id.widget_large_spacer_bottom,
                if (distributeLargeVerticalSpace) View.VISIBLE else View.GONE,
            )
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

            // 4) Vertical quota list (used by quota template AND 4x4 overview)
            if (followedQuotaMode || largeOverviewMode) {
                val capacity = if (largeOverviewMode) {
                    val contentWidthDp = (width - 28).coerceAtLeast(80)
                    val routeStageDp = if (activeRoute) {
                        widgetRouteCanvasHeightDp(
                            widthDp = contentWidthDp,
                            heightDp = height,
                            largeOverview = true,
                            showStations = true,
                        )
                    } else 0
                    minOf(
                        userMaxQuota,
                        widgetOverviewQuotaCapacity(
                            WidgetSizeTier.LARGE,
                            activeRoute,
                            height,
                            fontScale,
                            compactQuota,
                            routeCanvasDp = routeStageDp,
                        ),
                    )
                } else {
                    minOf(userMaxQuota, widgetQuotaItemCapacity(height, fontScale, compactQuota))
                }
                val visibleRows = followedQuotaRows.take(capacity)
                if (largeOverviewMode) {
                    val extraCount = (followedQuotaRows.size - visibleRows.size).coerceAtLeast(0)
                    view.setTextViewText(
                        R.id.widget_large_quota_count,
                        when {
                            followedQuotaRows.isEmpty() -> "去关注 →"
                            extraCount > 0 -> "${visibleRows.size}/${followedQuotaRows.size} 组 · +$extraCount"
                            else -> "${followedQuotaRows.size} 组"
                        },
                    )
                }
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
                    for (row in visibleRows) {
                        val rowView = if (compactQuota) compactQuotaRowView(context, row, foregroundColor)
                            else quotaRowView(context, row, now, foregroundColor)
                        view.addView(R.id.widget_quota_list, rowView)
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
            widgetTextViews.forEach { (viewId, defaultColor) ->
                view.setTextColor(viewId, foregroundColor ?: context.getColor(defaultColor))
            }
            view.setInt(
                R.id.widget_refresh_btn,
                "setColorFilter",
                foregroundColor ?: context.getColor(R.color.widget_muted),
            )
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

        private val widgetTextViews = mapOf(
            R.id.widget_title to R.color.widget_accent,
            R.id.widget_elapsed to R.color.widget_muted,
            R.id.widget_wide_route_agent to R.color.widget_ink,
            R.id.widget_wide_route_magpie to R.color.widget_ink,
            R.id.widget_wide_route_provider to R.color.widget_ink,
            R.id.widget_wide_route_detail to R.color.widget_muted,
            R.id.widget_wide_tokens_label to R.color.widget_muted,
            R.id.widget_wide_tokens_value to R.color.widget_ink,
            R.id.widget_wide_tokens_meta to R.color.widget_muted,
            R.id.widget_wide_quota_header to R.color.widget_muted,
            R.id.widget_value to R.color.widget_ink,
            R.id.widget_route_agent to R.color.widget_ink,
            R.id.widget_route_magpie to R.color.widget_ink,
            R.id.widget_route_provider to R.color.widget_ink,
            R.id.widget_detail to R.color.widget_ink,
            R.id.widget_route_time to R.color.widget_muted,
            R.id.widget_large_quota_header_title to R.color.widget_muted,
            R.id.widget_large_quota_count to R.color.widget_accent,
            R.id.widget_quota_empty to R.color.widget_muted,
            R.id.widget_time to R.color.widget_muted,
        )

        private fun setProviderPathOverlay(
            context: Context,
            view: RemoteViews,
            imageId: Int,
            provider: String?,
            visible: Boolean,
            foregroundColor: Int?,
        ) {
            if (!visible) {
                view.setViewVisibility(imageId, View.GONE)
                return
            }
            val density = context.resources.displayMetrics.density
            val width = (300 * density).roundToInt().coerceAtLeast(1)
            val height = (84 * density).roundToInt().coerceAtLeast(1)
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val iconResource = WidgetProviderIcon.resource(provider)
            val icon = context.getDrawable(iconResource)
            if (WidgetProviderIcon.monochrome(iconResource)) {
                icon?.mutate()?.setTint(foregroundColor ?: context.getColor(R.color.widget_ink))
            }
            val iconSize = (28 * density).roundToInt().coerceAtLeast(1)
            val centerX = (250 * density).roundToInt()
            val centerY = (60 * density).roundToInt()
            icon?.setBounds(
                centerX - iconSize / 2,
                centerY - iconSize / 2,
                centerX + iconSize / 2,
                centerY + iconSize / 2,
            )
            icon?.draw(Canvas(bitmap))
            view.setImageViewBitmap(imageId, bitmap)
            view.setContentDescription(imageId, "${WidgetProviderIcon.label(provider)} 品牌图标")
            view.setViewVisibility(imageId, View.VISIBLE)
        }

        private val quotaColumns = listOf(R.id.widget_quota_first, R.id.widget_quota_second)

        private fun compactQuotaRowView(context: Context, row: WidgetQuotaRow, foregroundColor: Int?): RemoteViews {
            val rowView = RemoteViews(context.packageName, R.layout.widget_quota_compact_item)
            rowView.setTextViewText(R.id.widget_quota_label, row.label)
            foregroundColor?.let { rowView.setTextColor(R.id.widget_quota_label, it) }
            val summary = SpannableStringBuilder()
            row.readings.forEachIndexed { index, reading ->
                if (index > 0) summary.append(" · ")
                val start = summary.length
                summary.append(reading.label)
                summary.setSpan(
                    ForegroundColorSpan(foregroundColor ?: context.getColor(quotaTextColor(reading.percent))),
                    start, summary.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                )
                val column = quotaColumns[index]
                val bar = RemoteViews(context.packageName, R.layout.widget_quota_bar)
                setQuotaBar(bar, reading.percent)
                rowView.setViewVisibility(column, View.VISIBLE)
                rowView.addView(column, bar)
            }
            if (row.readings.none { it.percent != null }) {
                rowView.setViewVisibility(R.id.widget_quota_compact_bars, View.GONE)
            }
            rowView.setTextViewText(R.id.widget_quota_compact_remaining, summary)
            return rowView
        }

        private fun quotaRowView(
            context: Context,
            row: WidgetQuotaRow,
            now: Instant,
            foregroundColor: Int?,
        ): RemoteViews {
            val rowView = RemoteViews(context.packageName, R.layout.widget_quota_item)
            rowView.setTextViewText(R.id.widget_quota_label, row.label)
            foregroundColor?.let { rowView.setTextColor(R.id.widget_quota_label, it) }
            row.readings.forEachIndexed { index, reading ->
                val column = quotaColumns[index]
                val block = RemoteViews(context.packageName, R.layout.widget_quota_window)
                block.setTextViewText(R.id.widget_quota_remaining, reading.label)
                block.setTextColor(
                    R.id.widget_quota_remaining,
                    foregroundColor ?: context.getColor(quotaTextColor(reading.percent)),
                )
                reading.resetAt?.let { resetAt ->
                    val reset = widgetResetCountdown(now, resetAt)
                    block.setTextViewText(R.id.widget_quota_reset, reset)
                    foregroundColor?.let { block.setTextColor(R.id.widget_quota_reset, it) }
                    block.setContentDescription(R.id.widget_quota_reset, if (resetAt > now) "$reset 后重置" else reset)
                    block.setViewVisibility(R.id.widget_quota_reset, View.VISIBLE)
                }
                setQuotaBar(block, reading.percent)
                rowView.setViewVisibility(column, View.VISIBLE)
                rowView.addView(column, block)
            }
            return rowView
        }

        private fun quotaBar(percent: Double): Int = when {
            percent <= 5.0 -> R.id.widget_quota_bar_danger
            percent <= 20.0 -> R.id.widget_quota_bar_warn
            else -> R.id.widget_quota_bar_normal
        }

        private fun quotaTextColor(percent: Double?): Int = when (percent?.let(::quotaBar)) {
            R.id.widget_quota_bar_danger -> R.color.widget_danger
            R.id.widget_quota_bar_warn -> R.color.widget_warn_text
            null -> R.color.widget_muted
            else -> R.color.widget_ink
        }

        private fun setQuotaBar(view: RemoteViews, percent: Double?) {
            if (percent == null) return
            val bar = quotaBar(percent)
            view.setViewVisibility(R.id.widget_quota_bar_wrap, View.VISIBLE)
            view.setViewVisibility(bar, View.VISIBLE)
            view.setProgressBar(bar, 100, percent.roundToInt().coerceIn(0, 100), false)
        }

        private fun followedQuotaRows(snapshot: JSONObject, id: String, preferences: JSONObject): List<WidgetQuotaRow> {
            val followed = preferences.optJSONObject("followed")?.optJSONArray(id) ?: return emptyList()
            val accounts = (0 until followed.length()).mapNotNull { followed.optString(it).takeIf(String::isNotBlank) }.toSet()
            if (accounts.isEmpty()) return emptyList()
            val windows = snapshot.optJSONObject("windows") ?: return emptyList()
            val readings = windows.keys().asSequence().mapNotNull { key ->
                val window = windows.optJSONObject(key) ?: return@mapNotNull null
                val account = window.str("supplierKey") ?: return@mapNotNull null
                val provider = window.str("provider") ?: window.str("name") ?: return@mapNotNull null
                WidgetQuotaWindow(
                    account = account,
                    provider = provider,
                    name = window.str("name") ?: provider,
                    windowName = window.str("windowName").orEmpty(),
                    groupName = window.opt("groupName") as? String,
                    percent = (window.opt("remainingPercent") as? Number)?.toDouble(),
                    display = window.str("display"),
                    resetAt = window.str("resetAt")?.let { raw -> runCatching { Instant.parse(raw) }.getOrNull() },
                )
            }.toList()
            return aggregateWidgetQuotas(readings, accounts)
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

private fun widgetQuotaRowHeight(scale: Float, compact: Boolean): Int =
    if (compact) ceil(12 * scale).toInt() + 9 else ceil(26 * scale).toInt() + 8

internal fun widgetQuotaItemCapacity(height: Int, fontScale: Float = 1f, compact: Boolean = false): Int {
    val scale = fontScale.coerceAtLeast(1f)
    val insets = if (height < 150) 12 else 28
    val header = if (height >= 100) maxOf(22, ceil(16 * scale).toInt()) else ceil(16 * scale).toInt()
    val footer = if (height >= 95) ceil(18 * scale).toInt() else 0
    return ((height - insets - header - footer) / widgetQuotaRowHeight(scale, compact)).coerceIn(1, 5)
}

internal fun widgetRouteCanvasHeightDp(
    widthDp: Int,
    heightDp: Int,
    largeOverview: Boolean,
    showStations: Boolean,
): Int {
    // widget_route_path viewport is 300x84 (aspect 0.28). Bounding height tightly to width
    // prevents fitCenter from introducing giant empty vertical bands in narrow-tall cells.
    val aspectHeight = (widthDp.coerceAtLeast(80) * 84f / 300f).roundToInt()
    return if (largeOverview) {
        val maxForCard = ((heightDp - 190).coerceAtLeast(48)).coerceAtMost(72)
        aspectHeight.coerceIn(48, maxForCard)
    } else {
        val reserved = if (showStations) 56 else 36
        val available = (heightDp - reserved).coerceAtLeast(36)
        val ideal = aspectHeight.coerceIn(40, 88)
        minOf(ideal, available)
    }
}

internal fun widgetOverviewQuotaCapacity(
    tier: WidgetSizeTier,
    activeRoute: Boolean,
    height: Int,
    fontScale: Float = 1f,
    compact: Boolean = false,
    routeCanvasDp: Int = 68,
): Int {
    val scale = fontScale.coerceAtLeast(1f)
    return when (tier) {
        WidgetSizeTier.SMALL -> 1
        WidgetSizeTier.MEDIUM -> {
            val fixed = 16 + 22 + 4 + ceil(33 * scale).toInt()
            ((height - fixed) / widgetQuotaRowHeight(scale, compact = true)).coerceIn(1, 3)
        }
        WidgetSizeTier.LARGE -> {
            val fixed = if (activeRoute) {
                30 + routeCanvasDp + ceil(96 * scale).toInt()
            } else {
                87 + ceil(75 * scale).toInt()
            }
            ((height - fixed) / widgetQuotaRowHeight(scale, compact)).coerceIn(1, 5)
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
