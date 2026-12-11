package com.magpie.mobilemonitor

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

internal class WidgetStore(
    private val context: Context,
    private val widgetIdProvider: (() -> IntArray)? = null,
    private val widgetRenderer: ((Int) -> Unit)? = null,
) {
    val preferences = context.getSharedPreferences("monitor_widgets", Context.MODE_PRIVATE)
    val catalog: JSONObject get() = json(preferences.getString("catalog", null))
    fun snapshots(id: String) = json(preferences.getString("snapshot.$id", null))
    fun binding(widget: Int) = json(preferences.getString("widget.$widget", null))
    fun widgetPreferences() = json(preferences.getString(WIDGET_PREFERENCES_KEY, null))
    fun widgets(): IntArray = widgetIdProvider?.invoke() ?: AppWidgetManager.getInstance(context)
        .getAppWidgetIds(ComponentName(context, MagpieWidgetProvider::class.java))

    fun ensureDefaultBinding(widget: Int): JSONObject {
        val existing = binding(widget)
        if (existing.length() > 0 && !existing.optBoolean("pendingGateway")) return existing
        val selected = catalog.keys().asSequence().filter { id ->
            catalog.optJSONObject(id)?.optBoolean("selected", false) == true
        }.sorted().firstOrNull().orEmpty()
        if (existing.optBoolean("pendingGateway") && selected.isEmpty()) return existing
        return JSONObject().put("id", selected).put("template", "routes").put("period", "today").also {
            if (selected.isEmpty()) it.put("pendingGateway", true)
            preferences.edit().putString("widget.$widget", it.toString()).apply()
        }
    }

    private fun renderWidget(widget: Int) {
        val renderer = widgetRenderer
        if (renderer != null) renderer(widget) else MagpieWidgetProvider.render(context, widget, this)
    }

    fun heightDp(widget: Int): Int = AppWidgetManager.getInstance(context).getAppWidgetOptions(widget)
        .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 120).takeIf { it > 0 } ?: 120

    private fun bindingRecords(): List<Map<String, Any?>> = widgets().map { widget ->
        val config = ensureDefaultBinding(widget)
        linkedMapOf<String, Any?>(
            "widgetId" to widget, "heightDp" to heightDp(widget),
            "id" to config.optString("id"),
            "template" to config.optString("template", "routes"),
            "period" to config.optString("period", "today"),
        ).apply { config.str("window")?.let { put("window", it) } }
    }

    private fun validatedBinding(arguments: Any?): Pair<Int, JSONObject> {
        val args = arguments as? Map<*, *> ?: error("Invalid widget binding")
        val widgetValue = args["widgetId"] as? Number ?: error("Invalid widget id")
        val widget = widgetValue.toInt()
        require(widgetValue.toDouble() == widget.toDouble()) { "Invalid widget id" }
        require(widgets().contains(widget)) { "Widget is not bound to this app" }
        val id = args["id"] as? String ?: error("Invalid gateway id")
        require(id.isEmpty() || catalog.optJSONObject(id) != null) { "Unknown gateway" }
        val template = args["template"] as? String ?: error("Invalid widget template")
        require(MagpieWidgetProvider.templates.containsKey(template)) { "Unknown widget template" }
        val period = args["period"] as? String ?: error("Invalid widget period")
        require(period == "today" || period == "7d") { "Unknown widget period" }
        val window = args["window"]?.let { it as? String ?: error("Invalid quota window") }
        val config = JSONObject().put("id", id).put("template", template).put("period", period)
        if (!window.isNullOrBlank()) config.put("window", window)
        return widget to config
    }

    private fun saveBinding(arguments: Any?) {
        val (widget, config) = validatedBinding(arguments)
        preferences.edit().putString("widget.$widget", config.toString()).apply()
        renderWidget(widget)
    }

    private fun saveWidgetPreferences(arguments: Any?) {
        val value = when (arguments) {
            is String -> JSONObject(arguments)
            is Map<*, *> -> {
                @Suppress("UNCHECKED_CAST")
                JSONObject(arguments as Map<String, Any?>)
            }
            else -> error("Invalid widget preferences")
        }
        require(value.opt("configured") is Boolean) { "Invalid configured flag" }
        val maxItems = value.opt("maxQuotaItems") as? Number ?: error("Invalid quota item limit")
        require(maxItems.toDouble() == maxItems.toInt().toDouble() && maxItems.toInt() in 1..5) {
            "Quota item limit must be between one and five"
        }
        val followed = value.optJSONObject("followed") ?: error("Invalid followed suppliers")
        for (gatewayId in followed.keys()) {
            val suppliers = followed.optJSONArray(gatewayId) ?: error("Invalid followed supplier list")
            for (index in 0 until suppliers.length()) {
                require(suppliers.opt(index) is String) { "Invalid supplier digest" }
            }
        }
        preferences.edit().putString(WIDGET_PREFERENCES_KEY, value.toString()).apply()
        redraw()
    }

    fun register(messenger: BinaryMessenger, takeLink: () -> String? = { null }, finished: (Boolean) -> Unit = {}): MethodChannel {
        val channel = MethodChannel(messenger, "magpie.mobile/widgets")
        channel.setMethodCallHandler { call, reply ->
            try {
                when (call.method) {
                    "catalog" -> {
                        val next = JSONObject(call.arguments as String)
                        val old = catalog
                        val edit = preferences.edit()
                        for (id in old.keys()) {
                            if (next.optJSONObject(id)?.optInt("version") != old.optJSONObject(id)?.optInt("version")) edit.remove("snapshot.$id")
                        }
                        edit.putString("catalog", next.toString()).apply()
                        redraw(); reply.success(null)
                    }
                    "clear" -> {
                        val id = call.arguments as String
                        preferences.edit().remove("snapshot.$id").apply()
                        redraw(id); reply.success(null)
                    }
                    "readSnapshot" -> reply.success(preferences.getString("snapshot.${call.argument<String>("id")}", null))
                    "writeSnapshot" -> {
                        val id = call.argument<String>("id")!!
                        val version = call.argument<Int>("version")
                        val value = call.argument<String>("snapshot")!!
                        val result = when {
                            catalog.optJSONObject(id)?.optInt("version") != version -> "removed"
                            preferences.getString("snapshot.$id", null) != call.argument<String>("previous") -> "conflict"
                            else -> {
                                val record = JSONObject(value)
                                require(record.optInt("schemaVersion") == 1 && record.optString("instanceId") == id)
                                preferences.edit().putString("snapshot.$id", value).apply()
                                redraw(id); "saved"
                            }
                        }
                        reply.success(result)
                    }
                    "takeLink" -> reply.success(takeLink())
                    "boundIds" -> reply.success(widgets().map { binding(it).optString("id") }.filter { catalog.has(it) }.distinct())
                    "bindings" -> reply.success(bindingRecords())
                    "saveBinding" -> { saveBinding(call.arguments); reply.success(null) }
                    "previewBinding" -> {
                        val (widget, draft) = validatedBinding(call.arguments)
                        reply.success(widgetPreview(context, this, widget, draft, call.argument<Int>("widthDp") ?: 320, heightDp(widget)))
                    }
                    "widgetPreferences" -> { saveWidgetPreferences(call.arguments); reply.success(null) }
                    "backgroundFinished" -> { reply.success(null); finished(call.arguments == true) }
                    else -> reply.notImplemented()
                }
            } catch (_: Exception) { reply.error("widget_storage", "无法读写小组件", null) }
        }
        return channel
    }

    fun redraw(id: String? = null) {
        for (widget in widgets()) if (id == null || binding(widget).optString("id") == id) renderWidget(widget)
    }
    private fun json(raw: String?): JSONObject = runCatching { JSONObject(raw ?: "{}") }.getOrDefault(JSONObject())

    companion object {
        internal const val WIDGET_PREFERENCES_KEY = "widget_preferences"
    }
}
