package com.magpie.mobilemonitor

import io.flutter.plugin.common.FlutterException
import org.json.JSONObject

class WidgetBindingInstrumentedTest : IsolatedWidgetTest() {
    fun testBindingsIncludeUnconfiguredWidgetsAndSaveOnlyTheValidatedTarget() {
        val rendered = mutableListOf<Int>()
        store = WidgetStore(
            context,
            widgetIdProvider = { intArrayOf(firstWidget, secondWidget, thirdWidget) },
            widgetRenderer = { rendered += it },
        )
        store.register(channels)
        catalog(
            firstId to account("Selected Gateway").put("selected", true),
            secondId to account("Existing Gateway"),
        )
        val secondBinding = JSONObject().put("id", secondId).put("template", "tokens")
            .put("period", "7d").put("window", "keep-this")
        store.preferences.edit().putString("widget.$secondWidget", secondBinding.toString()).commit()

        val records = widgets("bindings", null) as List<*>
        assertEquals(setOf(firstWidget, secondWidget, thirdWidget), records.map {
            (it as Map<*, *>)["widgetId"] as Int
        }.toSet())

        val first = records.single { (it as Map<*, *>)["widgetId"] == firstWidget } as Map<*, *>
        assertEquals(firstId, first["id"])
        assertEquals("overview", first["template"])
        assertEquals("today", first["period"])
        assertEquals("medium", first["sizeTier"])
        assertEquals(320, first["widthDp"])
        assertFalse(first.containsKey("window"))
        val existing = records.single { (it as Map<*, *>)["widgetId"] == secondWidget } as Map<*, *>
        assertEquals(secondId, existing["id"])
        assertEquals("tokens", existing["template"])
        assertEquals("keep-this", existing["window"])
        val third = records.single { (it as Map<*, *>)["widgetId"] == thirdWidget } as Map<*, *>
        assertEquals("overview", third["template"])
        assertEquals(firstId, third["id"])

        rendered.clear()
        widgets("saveBinding", mapOf(
            "widgetId" to firstWidget,
            "id" to secondId,
            "template" to "quota",
            "period" to "today",
            "window" to "weekly",
        ))
        assertEquals(listOf(firstWidget), rendered)
        assertEquals("weekly", store.binding(firstWidget).getString("window"))
        assertEquals(secondBinding.toString(), store.binding(secondWidget).toString())

        assertInvalidBinding(mapOf(
            "widgetId" to 9999, "id" to secondId, "template" to "routes", "period" to "today",
        ))
        assertInvalidBinding(mapOf(
            "widgetId" to thirdWidget, "id" to "unknown-gateway", "template" to "routes", "period" to "today",
        ))
        assertEquals(listOf(firstWidget), rendered)
    }

    fun testWidgetPreferencesAcceptMapPayloadAndRefreshWidgets() {
        val rendered = mutableListOf<Int>()
        store = WidgetStore(
            context,
            widgetIdProvider = { intArrayOf(firstWidget, secondWidget) },
            widgetRenderer = { rendered += it },
        )
        store.register(channels)
        val followed = mapOf(firstId to listOf("supplier-digest"))
        widgets("widgetPreferences", mapOf(
            "configured" to true,
            "maxQuotaItems" to 2,
            "followed" to followed,
        ))

        assertTrue(store.widgetPreferences().getBoolean("configured"))
        assertEquals(2, store.widgetPreferences().getInt("maxQuotaItems"))
        assertEquals(listOf("supplier-digest"), store.widgetPreferences().getJSONObject("followed")
            .getJSONArray(firstId).let { array -> (0 until array.length()).map(array::getString) })
        assertEquals(listOf(firstWidget, secondWidget), rendered)
    }

    fun testNewBindingUsesBlankGatewayWhenCatalogHasNoSelectedGateway() {
        store = WidgetStore(context, widgetIdProvider = { intArrayOf(thirdWidget) }, widgetRenderer = {})
        store.register(channels)
        catalog(firstId to account("Gateway A"), secondId to account("Gateway B"))

        val binding = (widgets("bindings", null) as List<*>).single() as Map<*, *>
        assertEquals(thirdWidget, binding["widgetId"])
        assertEquals("", binding["id"])
        assertEquals("overview", binding["template"])
        assertEquals("today", binding["period"])
    }

    private fun assertInvalidBinding(arguments: Map<String, Any?>) {
        try {
            widgets("saveBinding", arguments)
            fail("Invalid binding accepted")
        } catch (e: FlutterException) {
            assertEquals("widget_storage", e.code)
        }
    }
}
