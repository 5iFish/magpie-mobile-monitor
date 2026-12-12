package com.magpie.mobilemonitor

import android.view.View
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import java.text.NumberFormat
import java.time.Instant

class WidgetRenderingInstrumentedTest : IsolatedWidgetTest() {
    private val now = Instant.parse("2026-12-10T12:00:00Z")

    override fun setUp() {
        super.setUp()
        catalog(firstId to account("Fixture Gateway"))
    }

    fun testStatusAndBrowserDoNotConfuseGatewayHealthWithBrowserAvailability() {
        save(snapshot())
        val status = render("status")
        assertEquals("Fixture Gateway  /  网关状态", status.text(R.id.widget_title))
        assertEquals("已连接", status.text(R.id.widget_value))
        assertEquals("2 个请求处理中 · 今日 Token ${number(321)}", status.text(R.id.widget_detail))
        assertTrue(status.text(R.id.widget_time).startsWith("更新于"))
        val browser = render("browser")
        assertEquals("远端未提供", browser.text(R.id.widget_value))
        assertEquals("打开连接诊断", browser.text(R.id.widget_detail))

        save(snapshot().put("routeObservedAt", now.minusSeconds(15 * 60).toString()))
        val stale = render("status")
        assertEquals("待更新", stale.text(R.id.widget_value))
        assertTrue(stale.text(R.id.widget_time).startsWith("上次读数"))
    }

    fun testRoutesRespondToHostHeightAndStopTheElapsedDisplayWhenIdle() {
        save(snapshot())
        val full = render("routes", height = 85)
        assertEquals("fixture-provider", full.text(R.id.widget_value))
        assertEquals("agent → fixture-provider", full.text(R.id.widget_title))
        assertEquals("model · 已回退 · 还有 1 个请求", full.text(R.id.widget_detail))
        assertEquals(View.VISIBLE, full.visibilityOf(R.id.widget_detail))
        assertEquals(View.VISIBLE, full.visibilityOf(R.id.widget_elapsed))
        val small = render("routes", height = 84)
        assertEquals(full.text(R.id.widget_value), small.text(R.id.widget_value))
        assertEquals(full.text(R.id.widget_time), small.text(R.id.widget_time))
        assertEquals(View.GONE, small.visibilityOf(R.id.widget_detail))
        assertEquals(View.GONE, small.visibilityOf(R.id.widget_elapsed))
        save(snapshot().apply { remove("route"); put("activeCount", 0) })
        val idle = render("routes")
        assertEquals("现在空闲", idle.text(R.id.widget_value))
        assertEquals(View.GONE, idle.visibilityOf(R.id.widget_elapsed))
    }

    fun testActiveRouteHasAFlightAndReapplyingIdleOrStaleHidesIt() {
        val data = snapshot()
        data.getJSONObject("route").put("phase", "responding")
        save(data)
        val active = render("routes", height = 176)
        assertEquals(View.GONE, active.visibilityOf(R.id.widget_value))
        assertEquals(View.VISIBLE, active.visibilityOf(R.id.widget_route_stage))
        assertEquals(View.VISIBLE, active.visibilityOf(R.id.widget_route_labels))
        assertEquals("agent", active.text(R.id.widget_route_agent))
        assertEquals("fixture-provider", active.text(R.id.widget_route_provider))
        runTestOnUiThread {
            val density = context.resources.displayMetrics.density
            for (height in listOf(78, 95, 176)) {
                MagpieWidgetProvider.viewsFor(context, firstWidget, store, height, now).reapply(context, active)
                val widthPx = (318 * density).toInt()
                val heightPx = (height * density).toInt()
                active.measure(View.MeasureSpec.makeMeasureSpec(widthPx, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(heightPx, View.MeasureSpec.EXACTLY))
                active.layout(0, 0, widthPx, heightPx)
                val stage = active.findViewById<View>(R.id.widget_route_stage)
                assertTrue("Flight spans the card at ${height}dp", stage.width > widthPx * 0.85)
                assertTrue("Room for flight at ${height}dp", stage.height > heightPx * 0.35)
            }
        }
        val animated = android.animation.ValueAnimator.areAnimatorsEnabled()
        val flight = active.findViewById<android.widget.ProgressBar>(R.id.widget_flight)
        assertTrue(flight.indeterminateDrawable is android.graphics.drawable.AnimatedVectorDrawable)
        assertEquals(if (animated) View.VISIBLE else View.GONE, flight.visibility)
        assertEquals(if (animated) View.GONE else View.VISIBLE, active.visibilityOf(R.id.widget_flight_still))
        runTestOnUiThread {
            val preview = MagpieWidgetProvider.viewsFor(context, firstWidget, store, 140, now, preview = true).apply(context, null)
            assertEquals(View.VISIBLE, preview.visibilityOf(R.id.widget_flight_still))
            assertEquals(View.GONE, preview.visibilityOf(R.id.widget_flight))
        }
        for (state in listOf(snapshot().put("activeCount", 0), snapshot().put("routeObservedAt", now.minusSeconds(900).toString()))) {
            save(state)
            runTestOnUiThread { MagpieWidgetProvider.viewsFor(context, firstWidget, store, 140, now).reapply(context, active) }
            assertEquals(View.GONE, active.visibilityOf(R.id.widget_flight))
            assertEquals(View.GONE, active.visibilityOf(R.id.widget_flight_still))
        }
        save(snapshot())
        val tokens = render("tokens")
        assertEquals(View.GONE, tokens.visibilityOf(R.id.widget_flight))
        assertEquals(View.GONE, tokens.visibilityOf(R.id.widget_flight_still))
    }

    fun testTokensUseTheBoundPeriodAndItsOwnObservationTime() {
        save(snapshot())
        val week = render("tokens", period = "7d")
        assertEquals(number(654), week.text(R.id.widget_value))
        assertEquals("输入 ${number(400)} · 输出 ${number(200)} · 缓存 ${number(54)} · 最近 ${number(7)}",
            week.text(R.id.widget_detail))
        assertTrue(week.text(R.id.widget_time).startsWith("上次读数"))
        val today = render("tokens")
        assertEquals(number(321), today.text(R.id.widget_value))
        assertTrue(today.text(R.id.widget_time).startsWith("更新于"))
    }

    fun testQuotaUsesTheSelectedWindowRatherThanTheFirstAndPreservesUnknowns() {
        save(snapshot())
        val week = render("quota", window = "week")
        assertEquals("18%", week.text(R.id.widget_value))
        val detail = week.text(R.id.widget_detail)
        assertTrue(detail, detail.startsWith("Fixture plan · Weekly · 重置 1小时0分 · 上游读取 "))
        assertTrue(week.text(R.id.widget_time).startsWith("上次读数"))
        assertEquals("不限量", render("quota", window = "other").text(R.id.widget_value))
        assertEquals("暂无读数", render("quota", window = "removed").text(R.id.widget_value))
    }

    fun testFollowedQuotaListFiltersSuppliersAndRespectsPreferenceAndHostLimits() {
        try {
            val windows = JSONObject()
                .put("alpha", quotaWindow("Alpha", "Daily", "digest-a", 17.5))
                .put("bravo", quotaWindow("Bravo", "Weekly", "digest-b", 42.0))
                .put("charlie", quotaWindow("Charlie", "Monthly", "digest-c", 55.0))
                .put("delta", quotaWindow("Delta", "Annual", "digest-d", 66.0))
                .put("ignored", quotaWindow("Not followed", "Weekly", "digest-x", 99.0))
            save(JSONObject().put("schemaVersion", 1).put("instanceId", firstId)
                .put("quotaObservedAt", now.toString()).put("windows", windows))
            saveWidgetPreferences(maxItems = 5, followed = listOf("digest-a", "digest-b", "digest-c", "digest-d"))

            val mediumHost = render("quota", height = 120)
            val mediumRows = quotaRows(mediumHost)
            assertEquals(2, mediumRows.size)
            assertEquals(listOf("Alpha · Daily", "Bravo · Weekly"), mediumRows.map { it.label() })
            assertEquals("18%", mediumRows.first().remaining())

            val largeHost = render("quota", height = 180)
            val largeRows = quotaRows(largeHost)
            assertEquals(4, largeRows.size)
            assertFalse(largeRows.any { it.label().contains("Not followed") })

            saveWidgetPreferences(maxItems = 2, followed = listOf("digest-a", "digest-b", "digest-c", "digest-d"))
            assertEquals(2, quotaRows(render("quota", height = 180)).size)
        } finally {
            store.preferences.edit().remove(WidgetStore.WIDGET_PREFERENCES_KEY).commit()
        }
    }

    fun testEachWatchedProviderOccupiesOnlyOneRowAndLowestRemainingComesFirst() {
        try {
            save(JSONObject().put("schemaVersion", 1).put("instanceId", firstId).put("windows", JSONObject()
                .put("a", quotaWindow("Alpha", "Monthly", "seat-a", 68.0).put("provider", "alpha"))
                .put("b", quotaWindow("Alpha", "Weekly", "seat-a", 31.0).put("provider", "alpha"))
                .put("c", quotaWindow("Alpha", "Monthly", "seat-b", 29.0).put("provider", "alpha"))
                .put("d", quotaWindow("Alpha", "Unwatched", "seat-x", 0.0).put("provider", "alpha"))
                .put("e", quotaWindow("Zeta", "5 hours", "seat-z", 8.5).put("provider", "zeta"))))
            saveWidgetPreferences(5, listOf("seat-a", "seat-b", "seat-z"))
            val rows = quotaRows(render("quota", height = 180))
            assertEquals(listOf("Zeta · 5 hours", "Alpha · Monthly"), rows.map { it.label() })
            assertEquals(listOf("9%", "29%"), rows.map { it.remaining() })
        } finally { store.preferences.edit().remove(WidgetStore.WIDGET_PREFERENCES_KEY).commit() }
    }

    fun testConfiguredQuotaListShowsAnExplicitEmptyFollowMessage() {
        try {
            save(snapshot())
            saveWidgetPreferences(maxItems = 3, followed = emptyList())
            val view = render("quota")
            assertEquals(View.GONE, view.visibilityOf(R.id.widget_quota_list))
            assertEquals(View.VISIBLE, view.visibilityOf(R.id.widget_quota_empty))
            assertEquals("在 Magpie 中关注额度", view.text(R.id.widget_quota_empty))
        } finally {
            store.preferences.edit().remove(WidgetStore.WIDGET_PREFERENCES_KEY).commit()
        }
    }

    fun testEmptySnapshotAndRemovedGatewayShowDifferentStates() {
        for ((template, empty) in mapOf("status" to "等待读数", "routes" to "等待读数", "tokens" to "—")) {
            val view = render(template)
            assertEquals(template, empty, view.text(R.id.widget_value))
            assertEquals(template, "尚无快照", view.text(R.id.widget_time))
        }
        assertEquals("在 Magpie 中关注额度", render("quota").text(R.id.widget_quota_empty))
        val removed = render("status", instance = secondId)
        assertEquals("请选择网关", removed.text(R.id.widget_value))
        assertEquals("打开 Magpie 选择网关", removed.text(R.id.widget_detail))
    }

    fun testMedium2x4OverviewShowsDualColumnRouteOrTokensAndFollowedQuotas() {
        try {
            val windows = JSONObject()
                .put("a", quotaWindow("Claude", "5h", "seat-a", 15.0).put("provider", "claude"))
                .put("b", quotaWindow("Codex", "5h", "seat-b", 76.0).put("provider", "codex"))
                .put("x", quotaWindow("Unwatched", "5h", "seat-x", 3.0).put("provider", "other"))
            save(snapshot().put("windows", windows))
            saveWidgetPreferences(maxItems = 5, followed = listOf("seat-a", "seat-b"))

            val active = render("overview", height = 140, width = 320)
            assertEquals(View.VISIBLE, active.visibilityOf(R.id.widget_wide_overview))
            assertEquals(View.VISIBLE, active.visibilityOf(R.id.widget_wide_route_stage))
            assertEquals(View.GONE, active.visibilityOf(R.id.widget_wide_idle_box))
            assertEquals(View.VISIBLE, active.visibilityOf(R.id.widget_wide_quota_list))
            val wideRows = quotaRowsIn(active, R.id.widget_wide_quota_list)
            assertEquals(listOf("Claude · 5h", "Codex · 5h"), wideRows.map { it.label() })
            assertEquals("15%", wideRows.first().remaining())
            assertEquals(View.VISIBLE, wideRows.first().visibilityOf(R.id.widget_quota_bar_wrap))
            assertEquals(View.VISIBLE, wideRows.first().visibilityOf(R.id.widget_quota_bar_warn))

            save(snapshot().put("windows", windows).apply { remove("route"); put("activeCount", 0) })
            val idle = render("overview", height = 140, width = 320)
            assertEquals(View.VISIBLE, idle.visibilityOf(R.id.widget_wide_overview))
            assertEquals(View.GONE, idle.visibilityOf(R.id.widget_wide_route_stage))
            assertEquals(View.VISIBLE, idle.visibilityOf(R.id.widget_wide_idle_box))
            assertEquals(number(321), idle.text(R.id.widget_wide_tokens_value))

            saveWidgetPreferences(maxItems = 5, followed = emptyList())
            val unfollowed = render("overview", height = 140, width = 320)
            assertEquals(View.GONE, unfollowed.visibilityOf(R.id.widget_wide_quota_list))
            assertEquals(View.VISIBLE, unfollowed.visibilityOf(R.id.widget_wide_quota_empty))
            assertEquals("点此关注订阅额度 →", unfollowed.text(R.id.widget_wide_quota_empty))
        } finally {
            store.preferences.edit().remove(WidgetStore.WIDGET_PREFERENCES_KEY).commit()
        }
    }

    fun testLarge4x4OverviewShowsFullDashboardAndSmall2x2CollapsesToSingleFocus() {
        try {
            val windows = JSONObject()
                .put("a", quotaWindow("Claude", "5h", "seat-a", 4.0).put("provider", "claude").put("resetAt", now.plusSeconds(3600).toString()))
                .put("b", quotaWindow("Codex", "5h", "seat-b", 40.0).put("provider", "codex"))
                .put("c", quotaWindow("Gemini", "5h", "seat-c", 60.0).put("provider", "gemini"))
                .put("d", quotaWindow("Cursor", "月", "seat-d", 80.0).put("provider", "cursor"))
                .put("e", quotaWindow("Qwen", "周", "seat-e", 90.0).put("provider", "qwen"))
            save(snapshot().put("windows", windows))
            saveWidgetPreferences(maxItems = 5, followed = listOf("seat-a", "seat-b", "seat-c", "seat-d", "seat-e"))

            val largeActive = render("overview", height = 300, width = 320)
            assertEquals(View.GONE, largeActive.visibilityOf(R.id.widget_wide_overview))
            assertEquals(View.VISIBLE, largeActive.visibilityOf(R.id.widget_route_stage))
            assertEquals(View.VISIBLE, largeActive.visibilityOf(R.id.widget_large_tokens_bar))
            assertEquals(View.VISIBLE, largeActive.visibilityOf(R.id.widget_large_quota_header))
            assertEquals(View.VISIBLE, largeActive.visibilityOf(R.id.widget_quota_list))
            val activeRows = quotaRows(largeActive)
            assertEquals(3, activeRows.size)
            assertEquals(View.VISIBLE, activeRows.first().visibilityOf(R.id.widget_quota_bar_danger))
            assertEquals(View.VISIBLE, activeRows.first().visibilityOf(R.id.widget_quota_reset))

            save(snapshot().put("windows", windows).apply { remove("route"); put("activeCount", 0) })
            val largeIdle = render("overview", height = 300, width = 320)
            assertEquals(View.GONE, largeIdle.visibilityOf(R.id.widget_route_stage))
            assertEquals(View.VISIBLE, largeIdle.visibilityOf(R.id.widget_large_idle_bar))
            assertEquals(5, quotaRows(largeIdle).size)

            val smallIdle = render("overview", height = 140, width = 150)
            assertEquals(View.GONE, smallIdle.visibilityOf(R.id.widget_wide_overview))
            assertEquals(View.GONE, smallIdle.visibilityOf(R.id.widget_large_tokens_bar))
            assertEquals(View.VISIBLE, smallIdle.visibilityOf(R.id.widget_value))
            assertEquals(number(321), smallIdle.text(R.id.widget_value))
            assertEquals(View.VISIBLE, smallIdle.visibilityOf(R.id.widget_refresh_btn))

            store.setRefreshing(true, now.toEpochMilli())
            val refreshingView = render("status", height = 140, width = 320)
            assertEquals("刷新中…", refreshingView.text(R.id.widget_time))
            store.setRefreshing(false, now.toEpochMilli())
        } finally {
            store.preferences.edit().remove(WidgetStore.WIDGET_PREFERENCES_KEY).commit()
        }
    }

    private fun snapshot() = JSONObject().apply {
        put("schemaVersion", 1); put("instanceId", firstId); put("activeCount", 2)
        put("routeObservedAt", now.minusSeconds(899).toString())
        put("route", JSONObject().put("provider", "fixture-provider").put("agent", "agent").put("model", "model")
            .put("fallback", true).put("startedAt", now.minusSeconds(90).toString()))
        put("periods", JSONObject().put("today", JSONObject().put("tokens", 321).put("at", now.toString()))
            .put("7d", JSONObject().put("tokens", 654).put("input", 400).put("output", 200).put("cache", 54)
                .put("at", now.minusSeconds(10_000).toString())))
        put("settledTokens", 7)
        put("quotaObservedAt", now.minusSeconds(1_200).toString())
        put("windows", JSONObject().put("other", JSONObject().put("display", "不限量").put("remainingPercent", 17.5))
            .put("week", JSONObject().put("name", "Fixture plan").put("windowName", "Weekly").put("remainingPercent", 17.5)
                .put("resetAt", now.plusSeconds(3600).toString()).put("sourceAt", now.minusSeconds(86_400).toString())))
    }

    private fun save(value: JSONObject) {
        assertTrue(store.preferences.edit().putString("snapshot.$firstId", value.toString()).commit())
    }

    private fun render(
        template: String,
        period: String = "today",
        window: String? = null,
        height: Int = 120,
        instance: String = firstId,
        width: Int = 320,
    ): View {
        val config = JSONObject().put("id", instance).put("template", template).put("period", period).put("window", window)
        store.preferences.edit().putString("widget.$firstWidget", config.toString()).apply()
        lateinit var view: View
        runTestOnUiThread {
            view = MagpieWidgetProvider.viewsFor(context, firstWidget, store, height, now, width = width).apply(context, null)
        }
        return view
    }

    private fun quotaWindow(name: String, period: String, supplierKey: String, remaining: Double) = JSONObject()
        .put("supplierKey", supplierKey).put("name", name).put("windowName", period)
        .put("remainingPercent", remaining)

    private fun saveWidgetPreferences(maxItems: Int, followed: List<String>) {
        val value = JSONObject().put("configured", true).put("maxQuotaItems", maxItems)
            .put("followed", JSONObject().put(firstId, JSONArray(followed)))
        assertTrue(store.preferences.edit().putString(WidgetStore.WIDGET_PREFERENCES_KEY, value.toString()).commit())
    }

    private fun quotaRows(root: View): List<View> = quotaRowsIn(root, R.id.widget_quota_list)

    private fun quotaRowsIn(root: View, id: Int): List<View> {
        val list = root.findViewById<LinearLayout>(id)
        return (0 until list.childCount).map(list::getChildAt)
    }

    private fun View.label() = findViewById<TextView>(R.id.widget_quota_label).text.toString()
    private fun View.remaining() = findViewById<TextView>(R.id.widget_quota_remaining).text.toString()
    private fun number(value: Int) = NumberFormat.getIntegerInstance().format(value)
    private fun View.text(id: Int) = findViewById<TextView>(id).text.toString()
    private fun View.visibilityOf(id: Int) = findViewById<View>(id).visibility
}
