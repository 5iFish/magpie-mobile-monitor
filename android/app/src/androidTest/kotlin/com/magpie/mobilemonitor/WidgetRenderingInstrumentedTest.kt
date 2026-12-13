package com.magpie.mobilemonitor

import android.content.ComponentName
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.drawable.BitmapDrawable
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import org.xmlpull.v1.XmlPullParser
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

    fun testRouteSupplierIconsRenderAcrossAllTiersAndKeepGenericFallbacks() {
        val data = snapshot()
        data.getJSONObject("route").put("provider", "plugin:OPENAI/gpt-4o")
        save(data)

        val small = render("routes", height = 140, width = 150)
        assertEquals("plugin:OPENAI/gpt-4o", small.text(R.id.widget_route_provider))
        small.assertSupplierPathOverlay(R.id.widget_route_provider_path_overlay)

        val medium = render("overview", height = 140, width = 320)
        assertEquals("plugin:OPENAI/gpt-4o", medium.text(R.id.widget_wide_route_provider))
        medium.assertSupplierPathOverlay(R.id.widget_wide_route_provider_path_overlay)

        val large = render("overview", height = 300, width = 320)
        assertEquals("plugin:OPENAI/gpt-4o", large.text(R.id.widget_route_provider))
        large.assertSupplierPathOverlay(R.id.widget_route_provider_path_overlay)

        data.getJSONObject("route").put("provider", "Unlisted Research Engine")
        save(data)
        val unknown = render("routes", height = 140, width = 150)
        assertEquals("Unlisted Research Engine", unknown.text(R.id.widget_route_provider))
        unknown.assertSupplierPathOverlay(R.id.widget_route_provider_path_overlay)
        data.getJSONObject("route").put("provider", "")
        save(data)
        val empty = render("routes", height = 140, width = 150)
        assertEquals("等待上游", empty.text(R.id.widget_route_provider))
        empty.assertSupplierPathOverlay(R.id.widget_route_provider_path_overlay)
    }

    fun testCustomBackgroundAlphaOnlyAffectsRoundedBackgroundAndPreviews() {
        val custom = render("routes", height = 140, width = 150, backgroundColor = "#123456", backgroundAlpha = 0.5)
        val background = custom.findViewById<ImageView>(R.id.widget_background_layer)
        assertEquals(View.VISIBLE, background.visibility)
        val bitmap = (background.drawable as BitmapDrawable).bitmap
        val largeRaster = widgetBackgroundBitmap(3f, 320, 300, 0xFF263544.toInt(), 0.7f)
        assertEquals(480, largeRaster.width)
        assertEquals(450, largeRaster.height)
        largeRaster.recycle()
        val center = bitmap.getPixel(bitmap.width / 2, bitmap.height / 2)
        assertEquals(128, Color.alpha(center))
        assertEquals(Color.rgb(0x12, 0x34, 0x56), Color.rgb(Color.red(center), Color.green(center), Color.blue(center)))
        assertEquals(0, Color.alpha(bitmap.getPixel(0, 0)))
        assertEquals(Color.WHITE, custom.findViewById<TextView>(R.id.widget_title).currentTextColor)
        assertEquals(1f, custom.findViewById<TextView>(R.id.widget_title).alpha)
        val light = render("routes", height = 140, width = 150, backgroundColor = "#F5F2FF")
        assertEquals(Color.BLACK, light.findViewById<TextView>(R.id.widget_title).currentTextColor)

        lateinit var preview: View
        runTestOnUiThread {
            preview = MagpieWidgetProvider.viewsFor(
                context,
                firstWidget,
                store,
                140,
                now,
                configuration = JSONObject().put("id", firstId).put("template", "routes")
                    .put("backgroundColor", "#123456").put("backgroundAlpha", 0.5),
                preview = true,
                width = 150,
            ).apply(context, null)
        }
        assertEquals(View.VISIBLE, preview.findViewById<View>(R.id.widget_background_layer).visibility)

        val default = render("routes", height = 140, width = 150)
        assertEquals(View.GONE, default.findViewById<View>(R.id.widget_background_layer).visibility)
        runTestOnUiThread {
            MagpieWidgetProvider.viewsFor(context, firstWidget, store, 140, now, width = 150)
                .reapply(context, custom)
        }
        assertEquals(View.GONE, custom.findViewById<View>(R.id.widget_background_layer).visibility)
        assertEquals(context.getColor(R.color.widget_accent), custom.findViewById<TextView>(R.id.widget_title).currentTextColor)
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
            assertEquals(listOf("Alpha", "Bravo"), mediumRows.map { it.label() })
            assertEquals("Daily 18%", mediumRows.first().remaining())
            assertEquals("7d 42%", mediumRows.last().remaining())
            assertEquals(View.GONE, mediumRows.last().visibilityOf(R.id.widget_quota_second))

            val largeHost = render("quota", height = 210)
            val largeRows = quotaRows(largeHost)
            assertEquals(4, largeRows.size)
            assertFalse(largeRows.any { it.label().contains("Not followed") })

            saveWidgetPreferences(maxItems = 2, followed = listOf("digest-a", "digest-b", "digest-c", "digest-d"))
            assertEquals(2, quotaRows(render("quota", height = 180)).size)
        } finally {
            store.preferences.edit().remove(WidgetStore.WIDGET_PREFERENCES_KEY).commit()
        }
    }

    fun testFollowedQuotaRowsKeepAdditionalPeriodsInStableSupplierGroupOrder() {
        try {
            save(JSONObject().put("schemaVersion", 1).put("instanceId", firstId).put("windows", JSONObject()
                .put("a", quotaWindow("Alpha", "Monthly", "seat-a", 68.0).put("provider", "alpha"))
                .put("b", quotaWindow("Alpha", "Weekly", "seat-a", 31.0).put("provider", "alpha"))
                .put("c", quotaWindow("Alpha", "Monthly", "seat-b", 29.0).put("provider", "alpha"))
                .put("d", quotaWindow("Alpha", "Unwatched", "seat-x", 0.0).put("provider", "alpha"))
                .put("e", quotaWindow("Zeta", "5 hours", "seat-z", 8.5).put("provider", "zeta"))))
            saveWidgetPreferences(5, listOf("seat-a", "seat-b", "seat-z"))
            val rows = quotaRows(render("quota", height = 180))
            assertEquals(listOf("Alpha", "Alpha", "Zeta"), rows.map { it.label() })
            assertEquals(listOf("7d 31%", "Monthly 49%", "5h 9%"), rows.map { it.remaining() })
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
                .put("a", quotaWindow("Google Antigravity", "Claude & GPT · 5 hours", "seat-a", 15.0).put("provider", "agy"))
                .put("b", quotaWindow("Google Antigravity", "Claude & GPT · 7 days", "seat-a", 76.0).put("provider", "agy"))
                .put("c", quotaWindow("Google Antigravity", "Gemini · 5h", "seat-a", 19.0).put("provider", "agy"))
                .put("d", quotaWindow("ChatGPT", "Weekly", "seat-b", 80.0).put("provider", "codex"))
                .put("z", quotaWindow("Zeta", "5h", "seat-z", 0.5).put("provider", "zeta"))
                .put("x", quotaWindow("Unwatched", "5h", "seat-x", 3.0).put("provider", "other"))
            save(snapshot().put("windows", windows))
            val followed = listOf("seat-a", "seat-b", "seat-z")
            saveWidgetPreferences(maxItems = 5, followed = followed)

            val active = render("overview", height = 140, width = 320)
            assertEquals(View.VISIBLE, active.visibilityOf(R.id.widget_wide_overview))
            assertEquals(View.VISIBLE, active.visibilityOf(R.id.widget_wide_route_stage))
            assertEquals(View.GONE, active.visibilityOf(R.id.widget_wide_idle_box))
            assertEquals(View.VISIBLE, active.visibilityOf(R.id.widget_wide_quota_list))
            val wideRows = quotaRowsIn(active, R.id.widget_wide_quota_list)
            assertEquals(listOf("AGY · Gemini", "AGY · Claude/Codex", "ChatGPT"), wideRows.map { it.label() })
            assertEquals("关注额度 (+1)", active.text(R.id.widget_wide_quota_header))
            assertEquals("5h 19%", wideRows.first().text(R.id.widget_quota_compact_remaining))
            val pairedRow = wideRows[1]
            assertEquals("5h 15% · 7d 76%", pairedRow.text(R.id.widget_quota_compact_remaining))
            assertEquals(View.VISIBLE, pairedRow.quotaColumn(R.id.widget_quota_first).visibilityOf(R.id.widget_quota_bar_warn))
            assertEquals(View.VISIBLE, pairedRow.quotaColumn(R.id.widget_quota_second).visibilityOf(R.id.widget_quota_bar_normal))
            assertEquals(View.GONE, wideRows.last().visibilityOf(R.id.widget_quota_second))
            assertEquals("7d 80%", wideRows.last().text(R.id.widget_quota_compact_remaining))
            val groupLabel = pairedRow.findViewById<TextView>(R.id.widget_quota_label)
            assertEquals(0, groupLabel.layout.getEllipsisCount(0))
            val list = active.findViewById<LinearLayout>(R.id.widget_wide_quota_list)
            assertTrue(wideRows.last().bottom <= list.height)

            save(snapshot().put("windows", windows).apply { remove("route"); put("activeCount", 0) })
            val idle = render("overview", height = 140, width = 320)
            assertEquals(View.VISIBLE, idle.visibilityOf(R.id.widget_wide_overview))
            assertEquals(View.GONE, idle.visibilityOf(R.id.widget_wide_route_stage))
            assertEquals(View.VISIBLE, idle.visibilityOf(R.id.widget_wide_idle_box))
            assertEquals(number(321), idle.text(R.id.widget_wide_tokens_value))

            saveWidgetPreferences(maxItems = 1, followed = followed)
            val limited = render("overview", height = 140, width = 320)
            assertEquals("AGY · Gemini", quotaRowsIn(limited, R.id.widget_wide_quota_list).single().label())
            assertEquals("AGY · Gemini", quotaRows(render("overview", height = 300)).single().label())
            assertEquals("AGY · Gemini", quotaRows(render("quota", width = 150)).single().label())
            assertEquals("AGY · Gemini", quotaRows(render("quota", width = 320)).single().label())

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
                .put("a-week", quotaWindow("Claude", "Weekly", "seat-a", 68.0).put("provider", "claude").put("resetAt", now.plusSeconds(172800).toString()))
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
            assertEquals("3/5 组 · +2", largeActive.text(R.id.widget_large_quota_count))
            val hour = activeRows.first().quotaColumn(R.id.widget_quota_first)
            val week = activeRows.first().quotaColumn(R.id.widget_quota_second)
            assertEquals(View.VISIBLE, hour.visibilityOf(R.id.widget_quota_bar_danger))
            assertEquals("5h 4%", hour.remaining())
            assertEquals("1小时0分", hour.text(R.id.widget_quota_reset))
            assertEquals(View.VISIBLE, week.visibilityOf(R.id.widget_quota_bar_normal))
            assertEquals("7d 68%", week.remaining())
            assertEquals("2天0小时", week.text(R.id.widget_quota_reset))
            assertEquals(View.GONE, activeRows[1].visibilityOf(R.id.widget_quota_second))

            // Narrow-tall 4x4 grid must keep the route stage proportional instead of stretching vertically.
            val narrowTall = render("overview", height = 520, width = 225)
            val narrowHeader = narrowTall.findViewById<View>(R.id.widget_title)
            val narrowStage = narrowTall.findViewById<View>(R.id.widget_route_stage)
            val narrowCanvas = narrowTall.findViewById<View>(R.id.widget_route_canvas)
            val narrowFooter = narrowTall.findViewById<View>(R.id.widget_time)
            val density = context.resources.displayMetrics.density
            assertTrue(
                "Header stays anchored near the top (top=${narrowHeader.top})",
                narrowHeader.top <= (24 * density).toInt(),
            )
            assertTrue(
                "Route canvas should stay compact in narrow-tall cells (got ${narrowCanvas.height}px)",
                narrowCanvas.height <= (90 * density).toInt(),
            )
            assertTrue(
                "Route stage should not swallow vertical height (stage=${narrowStage.height}, root=${narrowTall.height})",
                narrowStage.height < narrowTall.height * 0.30,
            )
            assertTrue(narrowFooter.bottom <= narrowTall.height - narrowTall.paddingBottom)

            save(snapshot().put("windows", windows).apply { remove("route"); put("activeCount", 0) })
            val largeIdle = render("overview", height = 300, width = 320)
            assertEquals(View.GONE, largeIdle.visibilityOf(R.id.widget_route_stage))
            assertEquals(View.VISIBLE, largeIdle.visibilityOf(R.id.widget_large_idle_bar))
            assertEquals(4, quotaRows(largeIdle).size)
            assertEquals("4/5 组 · +1", largeIdle.text(R.id.widget_large_quota_count))
            val expandedIdle = render("overview", height = 340, width = 320)
            assertEquals(5, quotaRows(expandedIdle).size)
            for (view in listOf(largeIdle, expandedIdle)) {
                val quotaList = view.findViewById<LinearLayout>(R.id.widget_quota_list)
                assertTrue(quotaRows(view).last().bottom <= quotaList.height)
                val footer = view.findViewById<View>(R.id.widget_time)
                assertTrue("footer=${footer.bottom}, height=${view.height}, padding=${view.paddingBottom}, row=${quotaRows(view).first().height}, list=${quotaList.height}",
                    footer.bottom <= view.height - view.paddingBottom)
            }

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

    fun testSystemPickerUsesDistinctNativeImagesOnEveryAndroidPreviewPath() {
        val cases = listOf(
            Triple(MagpieWidgetSmallProvider::class.java, R.drawable.widget_preview_small, R.layout.widget_picker_preview_small),
            Triple(MagpieWidgetProvider::class.java, R.drawable.widget_preview_medium, R.layout.widget_picker_preview_medium),
            Triple(MagpieWidgetLargeProvider::class.java, R.drawable.widget_preview_large, R.layout.widget_picker_preview_large),
        )
        val dimensions = mutableSetOf<Pair<Int, Int>>()
        for ((provider, imageResource, layoutResource) in cases) {
            val receiver = context.packageManager.getReceiverInfo(
                ComponentName(context, provider),
                PackageManager.GET_META_DATA,
            )
            val infoXml = context.resources.getXml(receiver.metaData.getInt("android.appwidget.provider"))
            var previewImage = 0
            var previewLayout = 0
            while (infoXml.next() != XmlPullParser.END_DOCUMENT) {
                if (infoXml.eventType == XmlPullParser.START_TAG && infoXml.name == "appwidget-provider") {
                    previewImage = infoXml.getAttributeResourceValue("http://schemas.android.com/apk/res/android", "previewImage", 0)
                    previewLayout = infoXml.getAttributeResourceValue("http://schemas.android.com/apk/res/android", "previewLayout", 0)
                    break
                }
            }
            infoXml.close()
            assertEquals(imageResource, previewImage)
            assertEquals(layoutResource, previewLayout)

            val layoutXml = context.resources.getXml(previewLayout)
            var layoutImage = 0
            while (layoutXml.next() != XmlPullParser.END_DOCUMENT) {
                if (layoutXml.eventType == XmlPullParser.START_TAG && layoutXml.name == "ImageView") {
                    layoutImage = layoutXml.getAttributeResourceValue("http://schemas.android.com/apk/res/android", "src", 0)
                    break
                }
            }
            layoutXml.close()
            assertEquals(imageResource, layoutImage)

            val bitmap = BitmapFactory.decodeResource(context.resources, previewImage)
            assertNotNull(bitmap)
            dimensions.add(bitmap.width to bitmap.height)
            assertTrue(bitmap.width > 100 && bitmap.height > 70)
            bitmap.recycle()
        }
        assertEquals("Each picker size must have a distinct preview", 3, dimensions.size)
    }

    fun testExportDistinctSystemPickerFallbackImagesFromNativeRenderer() {
        catalog(firstId to account("示例网关 · 模拟数据"))
        val sampleNow = Instant.now()
        val active = snapshot().apply {
            put("routeObservedAt", sampleNow.toString())
            getJSONObject("route").put("agent", "示例 Agent")
                .put("provider", "OpenAI · 模拟").put("startedAt", sampleNow.minusSeconds(90).toString())
            put("windows", JSONObject()
                .put("chat-5h", quotaWindow("ChatGPT Plus", "5h", "sample-chat", 82.0).put("provider", "openai"))
                .put("chat-7d", quotaWindow("ChatGPT Plus", "7d", "sample-chat", 61.0).put("provider", "openai"))
                .put("claude-5h", quotaWindow("Claude Pro", "5h", "sample-claude", 76.0).put("provider", "claude"))
                .put("claude-7d", quotaWindow("Claude Pro", "7d", "sample-claude", 45.0).put("provider", "claude")))
        }
        val idle = JSONObject(active.toString()).apply { remove("route"); put("activeCount", 0) }
        saveWidgetPreferences(5, listOf("sample-chat", "sample-claude"))
        val samples = listOf(
            listOf("widget-picker-preview-small.png", "routes", 150, 140, active),
            listOf("widget-picker-preview-medium.png", "overview", 320, 140, idle),
            listOf("widget-picker-preview-large.png", "overview", 320, 300, active),
        )
        for ((fileName, template, widthRaw, heightRaw, data) in samples) {
            val width = widthRaw as Int
            val height = heightRaw as Int
            save(data as JSONObject)
            val config = JSONObject().put("id", firstId).put("template", template)
            lateinit var bytes: ByteArray
            runTestOnUiThread { bytes = widgetPreview(context, store, firstWidget, config, width, height) }
            assertTrue("Native preview $fileName should contain rendered content", bytes.size > 2_000)
            context.filesDir.resolve(fileName as String).writeBytes(bytes)
        }
    }

    private fun View.assertSupplierPathOverlay(id: Int) {
        val overlay = findViewById<ImageView>(id)
        assertEquals(View.VISIBLE, overlay.visibility)
        val bitmap = (overlay.drawable as BitmapDrawable).bitmap
        val hasBrandPixels = (0 until bitmap.height).any { y ->
            (0 until bitmap.width).any { x -> Color.alpha(bitmap.getPixel(x, y)) > 0 }
        }
        assertTrue("Supplier mark should be locally rendered in the bird path", hasBrandPixels)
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
        backgroundColor: String? = null,
        backgroundAlpha: Double = 1.0,
    ): View {
        val config = JSONObject().put("id", instance).put("template", template).put("period", period).put("window", window)
            .put("backgroundAlpha", backgroundAlpha).apply { backgroundColor?.let { put("backgroundColor", it) } }
        store.preferences.edit().putString("widget.$firstWidget", config.toString()).apply()
        lateinit var view: View
        runTestOnUiThread {
            view = MagpieWidgetProvider.viewsFor(context, firstWidget, store, height, now, width = width).apply(context, null)
            val density = context.resources.displayMetrics.density
            val widthPx = (width * density).toInt()
            val heightPx = (height * density).toInt()
            view.measure(
                View.MeasureSpec.makeMeasureSpec(widthPx, View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(heightPx, View.MeasureSpec.EXACTLY),
            )
            view.layout(0, 0, widthPx, heightPx)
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

    private fun View.quotaColumn(id: Int): View = findViewById(id)
    private fun View.label() = findViewById<TextView>(R.id.widget_quota_label).text.toString()
    private fun View.remaining() = findViewById<TextView>(R.id.widget_quota_remaining).text.toString()
    private fun number(value: Int) = NumberFormat.getIntegerInstance().format(value)
    private fun View.text(id: Int) = findViewById<TextView>(id).text.toString()
    private fun View.visibilityOf(id: Int) = findViewById<View>(id).visibility
}
