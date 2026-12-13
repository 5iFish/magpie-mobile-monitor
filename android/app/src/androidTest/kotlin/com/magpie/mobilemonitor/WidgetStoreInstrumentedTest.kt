@file:Suppress("DEPRECATION") // Platform test runner: no AndroidX test runtime in the app.

package com.magpie.mobilemonitor

import android.content.Context
import android.test.InstrumentationTestCase
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import org.json.JSONObject
import java.nio.ByteBuffer
import java.util.UUID

class WidgetStoreInstrumentedTest : IsolatedWidgetTest() {
    fun testConfigurationAndDeletionArePerWidgetNotPerApp() {
        store = WidgetStore(context, widgetIdProvider = { intArrayOf(firstWidget, secondWidget) }, widgetRenderer = {})
        store.register(channels)
        catalog(firstId to account("Test A"), secondId to account("Test B"))
        assertEquals("saved", write(secondId, 1, snapshot(secondId, 9).put("windows", JSONObject()
            .put("window-b", JSONObject().put("name", "B plan").put("windowName", "Week")))))
        widgets("saveBinding", mapOf("widgetId" to firstWidget, "id" to firstId, "template" to "tokens", "period" to "7d"))
        widgets("saveBinding", mapOf("widgetId" to secondWidget, "id" to secondId, "template" to "quota", "period" to "today", "window" to "window-b"))

        val a = store.binding(firstWidget)
        assertEquals(firstId, a.getString("id"))
        assertEquals("tokens", a.getString("template"))
        assertEquals("7d", a.getString("period"))
        val b = store.binding(secondWidget)
        assertEquals(secondId, b.getString("id"))
        assertEquals("quota", b.getString("template"))
        assertEquals("window-b", b.getString("window"))

        MagpieWidgetProvider().onDeleted(context, intArrayOf(firstWidget))
        assertEquals(0, store.binding(firstWidget).length())
        assertEquals(secondId, store.binding(secondWidget).getString("id"))
        assertEquals(9, store.snapshots(secondId).getInt("settledTokens"))
    }

    fun testAppearanceMigratesDefaultsAndPersistsPerWidgetAcrossStoreInstances() {
        store = WidgetStore(context, widgetIdProvider = { intArrayOf(firstWidget, secondWidget) }, widgetRenderer = {})
        store.register(channels)
        catalog(firstId to account("Test A"), secondId to account("Test B"))
        widgets("saveBinding", mapOf("widgetId" to firstWidget, "id" to firstId, "template" to "routes", "period" to "today"))
        widgets("saveBinding", mapOf(
            "widgetId" to secondWidget,
            "id" to secondId,
            "template" to "overview",
            "period" to "today",
            "backgroundColor" to "#123456",
            "backgroundAlpha" to 0.6,
        ))

        assertEquals(WidgetAppearance(null, 1f), WidgetAppearance.from(store.binding(firstWidget)))
        assertEquals(WidgetAppearance(0xFF123456.toInt(), 0.6f), WidgetAppearance.from(store.binding(secondWidget)))
        val rows = widgets("bindings", null) as List<*>
        val second = rows.filterIsInstance<Map<*, *>>().single { it["widgetId"] == secondWidget }
        assertEquals("#123456", second["backgroundColor"])
        assertEquals(0.6, second["backgroundAlpha"])

        store = WidgetStore(context, widgetIdProvider = { intArrayOf(firstWidget, secondWidget) }, widgetRenderer = {})
        assertEquals(WidgetAppearance(null, 1f), WidgetAppearance.from(store.binding(firstWidget)))
        assertEquals(WidgetAppearance(0xFF123456.toInt(), 0.6f), WidgetAppearance.from(store.binding(secondWidget)))
        store.redraw()
        assertEquals(WidgetAppearance(0xFF123456.toInt(), 0.6f), WidgetAppearance.from(store.binding(secondWidget)))

        store.preferences.edit().putString(
            "widget.$secondWidget",
            JSONObject(store.binding(secondWidget).toString())
                .put("backgroundColor", "not-a-color")
                .put("backgroundAlpha", -3)
                .toString(),
        ).commit()
        assertEquals(WidgetAppearance(null, WidgetAppearance.MIN_ALPHA), WidgetAppearance.from(store.binding(secondWidget)))
        store.preferences.edit().putString(
            "widget.$secondWidget",
            JSONObject(store.binding(secondWidget).toString())
                .put("backgroundColor", "#123456")
                .put("backgroundAlpha", 0.6)
                .toString(),
        ).commit()

        try {
            widgets("saveBinding", mapOf(
                "widgetId" to secondWidget,
                "id" to secondId,
                "template" to "overview",
                "period" to "today",
                "backgroundColor" to "not-a-color",
                "backgroundAlpha" to 0.7,
            ))
            fail("Invalid custom color accepted")
        } catch (error: io.flutter.plugin.common.FlutterException) {
            assertEquals("widget_storage", error.code)
        }
        assertEquals(WidgetAppearance(0xFF123456.toInt(), 0.6f), WidgetAppearance.from(store.binding(secondWidget)))
    }

    fun testPendingGatewaySelectionPreservesAppearanceAndPeriod() {
        store = WidgetStore(context, widgetIdProvider = { intArrayOf(firstWidget) }, widgetRenderer = {})
        store.preferences.edit().putString("catalog", JSONObject().toString())
            .putString("widget.$firstWidget", JSONObject()
                .put("id", "").put("template", "tokens").put("period", "7d")
                .put("pendingGateway", true).put("backgroundColor", "#123456")
                .put("backgroundAlpha", 0.7).toString()).commit()
        store.preferences.edit().putString("catalog", JSONObject()
            .put(firstId, account("Test A").put("selected", true)).toString()).commit()
        val bound = store.ensureDefaultBinding(firstWidget)
        assertEquals(firstId, bound.getString("id"))
        assertEquals("7d", bound.getString("period"))
        assertFalse(bound.optBoolean("pendingGateway"))
        assertEquals(WidgetAppearance(0xFF123456.toInt(), 0.7f), WidgetAppearance.from(bound))
    }

    fun testCatalogRotationConflictAndTargetedClearPreserveOtherSnapshots() {
        catalog(firstId to account("A"), secondId to account("B", 4))
        val a = snapshot(firstId, 13)
        val b = snapshot(secondId, 29)
        assertEquals("saved", write(firstId, 1, a))
        assertEquals("saved", write(secondId, 4, b))
        val refreshed = snapshot(secondId, 31)
        assertEquals("saved", write(secondId, 4, refreshed, b.toString()))
        assertEquals("conflict", write(secondId, 4, snapshot(secondId, 99), b.toString()))
        assertEquals(refreshed.toString(), read(secondId))

        catalog(firstId to account("A", 2), secondId to account("Renamed B", 4))
        assertNull(read(firstId))
        assertEquals("removed", write(firstId, 1, a)) // In-flight read with the old credentials.
        assertNull(read(firstId))
        assertEquals(refreshed.toString(), read(secondId))
        assertEquals("saved", write(firstId, 2, a))
        widgets("clear", firstId)
        assertNull(read(firstId))
        assertEquals(refreshed.toString(), read(secondId))

        widgets("catalog", store.catalog.apply { remove(secondId) }.toString())
        assertNull(read(secondId))
        assertEquals("removed", write(secondId, 4, b))
    }

    fun testBadSchemaAndCrossInstanceWritesCannotReplaceTheSnapshot() {
        catalog(firstId to account("A"))
        val good = snapshot(firstId, 13)
        assertEquals("saved", write(firstId, 1, good))
        for (bad in listOf(snapshot(firstId, 99).put("schemaVersion", 2), snapshot(secondId, 99))) {
            try {
                write(firstId, 1, bad, good.toString())
                fail("Invalid snapshot accepted")
            } catch (e: io.flutter.plugin.common.FlutterException) {
                assertEquals("widget_storage", e.code)
            }
            assertEquals(good.toString(), read(firstId))
        }
    }

    private fun snapshot(id: String, tokens: Int) = JSONObject()
        .put("schemaVersion", 1).put("instanceId", id).put("settledTokens", tokens)

    private fun read(id: String) = widgets("readSnapshot", mapOf("id" to id)) as String?
    private fun write(id: String, version: Int, value: JSONObject, previous: String? = null) = widgets(
        "writeSnapshot", mapOf("id" to id, "version" to version, "previous" to previous, "snapshot" to value.toString()),
    )
}

abstract class IsolatedWidgetTest : InstrumentationTestCase() {
    protected lateinit var context: Context
    internal lateinit var store: WidgetStore
    internal val channels = TestChannels()
    protected val firstId = "widget-test-${UUID.randomUUID()}"
    protected val secondId = "widget-test-${UUID.randomUUID()}"
    // The system allocates positive widget IDs. These two belong only to this suite.
    protected val firstWidget = -4101
    protected val secondWidget = -4102
    protected val thirdWidget = -4103

    override fun setUp() {
        super.setUp()
        context = instrumentation.targetContext
        check(context.packageName == "com.magpie.mobilemonitor.testing") { "Use the -PmagpieWidgetTests debug app" }
        store = WidgetStore(context)
        store.register(channels)
    }

    override fun tearDown() {
        try {
            val catalog = store.catalog.apply { remove(firstId); remove(secondId) }
            assertTrue(store.preferences.edit().putString("catalog", catalog.toString())
                .remove("snapshot.$firstId").remove("snapshot.$secondId")
                .remove("widget.$firstWidget").remove("widget.$secondWidget").remove("widget.$thirdWidget")
                .remove(WidgetStore.WIDGET_PREFERENCES_KEY)
                .remove(WidgetStore.LIVE_SYNC_KEY)
                .remove(WidgetStore.REFRESHING_UNTIL_KEY).commit())
        } finally {
            super.tearDown()
        }
    }

    protected fun account(name: String, version: Int = 1) = JSONObject().put("name", name).put("version", version)
    protected fun catalog(vararg entries: Pair<String, JSONObject>) {
        val catalog = store.catalog
        for ((id, account) in entries) catalog.put(id, account)
        widgets("catalog", catalog.toString())
    }
    protected fun widgets(method: String, args: Any?) = channels.call("magpie.mobile/widgets", method, args)
}

// Exercise the native handlers with the real Flutter codec, without starting a Dart UI engine.
internal class TestChannels : BinaryMessenger {
    private val handlers = mutableMapOf<String, BinaryMessenger.BinaryMessageHandler?>()
    override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) { handlers[channel] = handler }
    override fun send(channel: String, message: ByteBuffer?) = error("Unexpected outbound $channel message")
    override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) = error("Unexpected outbound $channel message")

    fun call(channel: String, method: String, args: Any?): Any? {
        val codec = StandardMethodCodec.INSTANCE
        val request = codec.encodeMethodCall(MethodCall(method, args)).apply { flip() }
        var reply: ByteBuffer? = null
        checkNotNull(handlers[channel]).onMessage(request) { reply = it }
        return codec.decodeEnvelope(checkNotNull(reply) { "No response to $method" }.apply { flip() })
    }
}
