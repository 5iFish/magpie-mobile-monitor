package com.magpie.mobilemonitor

import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.graphics.BitmapFactory
import org.json.JSONObject

class WidgetEditorLayoutInstrumentedTest : IsolatedWidgetTest() {
    fun testInAppPreviewUsesRealRemoteViewsWithoutWritingTheDraft() {
        store = WidgetStore(context, widgetIdProvider = { intArrayOf(firstWidget) }, widgetRenderer = {})
        store.register(channels)
        catalog(firstId to account("Preview"))
        val original = JSONObject().put("id", firstId).put("template", "quota").put("window", "old-window")
        store.preferences.edit().putString("widget.$firstWidget", original.toString()).commit()
        val arguments = mapOf("widgetId" to firstWidget, "id" to firstId, "template" to "routes", "period" to "today", "widthDp" to 300)
        lateinit var png: ByteArray
        runTestOnUiThread { png = widgets("previewBinding", arguments) as ByteArray }
        val image = BitmapFactory.decodeByteArray(png, 0, png.size)
        assertNotNull("Flutter receives the actual Android preview", image)
        assertTrue(image.width >= 300 && image.height >= 78)
        image.recycle()
        assertEquals("Preview must not save", original.toString(), store.binding(firstWidget).toString())
    }

    fun testNewWidgetDoesNotRequireALauncherEditorAndDefaultsBySize() {
        val manager = AppWidgetManager.getInstance(context)
        val host = AppWidgetHost(context, 0x4d48)
        val cases = listOf(
            MagpieWidgetSmallProvider::class.java to "routes",
            MagpieWidgetProvider::class.java to "overview",
            MagpieWidgetLargeProvider::class.java to "overview",
        )
        catalog(firstId to account("Selected").put("selected", true))
        for ((providerClass, expectedTemplate) in cases) {
            val id = host.allocateAppWidgetId()
            try {
                val component = ComponentName(context, providerClass)
                assertTrue(manager.bindAppWidgetIdIfAllowed(id, component))
                assertNull("The launcher should not ask for an editor", manager.getAppWidgetInfo(id).configure)
                val config = store.ensureDefaultBinding(id)
                assertEquals(providerClass.simpleName, expectedTemplate, config.getString("template"))
                assertEquals(firstId, config.getString("id"))
            } finally {
                host.deleteAppWidgetId(id)
                store.preferences.edit().remove("widget.$id").apply()
            }
        }
    }
}
