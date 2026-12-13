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

    fun widgets(): IntArray {
        widgetIdProvider?.let { return it() }
        val manager = AppWidgetManager.getInstance(context)
        val ids = LinkedHashSet<Int>()
        for (provider in providerComponents(context)) {
            for (id in manager.getAppWidgetIds(provider)) ids.add(id)
        }
        return ids.toIntArray()
    }

    fun boundGatewayIds(): List<String> =
        widgets().map { binding(it).optString("id") }.filter { catalog.has(it) }.distinct()

    fun isLiveSyncEnabled(): Boolean = preferences.getBoolean(LIVE_SYNC_KEY, false)

    fun setLiveSyncEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(LIVE_SYNC_KEY, enabled).apply()
    }

    fun isRefreshing(nowMs: Long = System.currentTimeMillis()): Boolean =
        preferences.getLong(REFRESHING_UNTIL_KEY, 0L) > nowMs

    fun setRefreshing(refreshing: Boolean, nowMs: Long = System.currentTimeMillis()) {
        val edit = preferences.edit()
        if (refreshing) {
            edit.putLong(REFRESHING_UNTIL_KEY, nowMs + 15_000L)
        } else {
            edit.remove(REFRESHING_UNTIL_KEY)
        }
        edit.apply()
    }

    fun updateSnapshotAtomic(
        id: String,
        version: Int,
        transform: (JSONObject?) -> JSONObject,
    ): Boolean = synchronized(snapshotLock) {
        if (catalog.optJSONObject(id)?.optInt("version") != version) return@synchronized false
        val previousRaw = preferences.getString("snapshot.$id", null)
        val previous = previousRaw?.let { runCatching { JSONObject(it) }.getOrNull() }
        val next = transform(previous)
        if (next.optInt("schemaVersion") != 1 || next.optString("instanceId") != id) {
            return@synchronized false
        }
        val encoded = next.toString()
        if (encoded == previousRaw) return@synchronized true
        preferences.edit().putString("snapshot.$id", encoded).apply()
        redraw(id)
        true
    }

    fun providerTier(widget: Int): WidgetSizeTier? {
        val className = runCatching {
            AppWidgetManager.getInstance(context).getAppWidgetInfo(widget)?.provider?.className
        }.getOrNull() ?: return null
        return when (className) {
            MagpieWidgetSmallProvider::class.java.name -> WidgetSizeTier.SMALL
            MagpieWidgetLargeProvider::class.java.name -> WidgetSizeTier.LARGE
            MagpieWidgetProvider::class.java.name -> WidgetSizeTier.MEDIUM
            else -> null
        }
    }

    fun defaultTemplateFor(widget: Int): String {
        val tier = providerTier(widget) ?: widgetSizeTier(widthDp(widget), heightDp(widget))
        return if (tier == WidgetSizeTier.SMALL) "routes" else "overview"
    }

    fun ensureDefaultBinding(widget: Int): JSONObject {
        val existing = binding(widget)
        if (existing.length() > 0 && !existing.optBoolean("pendingGateway")) return existing
        val selected = catalog.keys().asSequence().filter { id ->
            catalog.optJSONObject(id)?.optBoolean("selected", false) == true
        }.sorted().firstOrNull().orEmpty()
        if (existing.optBoolean("pendingGateway") && selected.isEmpty()) return existing
        val template = if (existing.has("template")) {
            existing.optString("template", defaultTemplateFor(widget))
        } else {
            defaultTemplateFor(widget)
        }
        return JSONObject(existing.toString()).put("id", selected).put("template", template)
            .put("period", existing.str("period") ?: "today").also {
            if (selected.isEmpty()) it.put("pendingGateway", true) else it.remove("pendingGateway")
            preferences.edit().putString("widget.$widget", it.toString()).apply()
        }
    }

    private fun renderWidget(widget: Int) {
        val renderer = widgetRenderer
        if (renderer != null) renderer(widget) else MagpieWidgetProvider.render(context, widget, this)
    }

    fun widthDp(widget: Int): Int {
        val options = runCatching {
            AppWidgetManager.getInstance(context).getAppWidgetOptions(widget)
        }.getOrNull()
        val measured = widgetAxisDp(
            portrait = context.resources.configuration.orientation != android.content.res.Configuration.ORIENTATION_LANDSCAPE,
            minVal = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0) ?: 0,
            maxVal = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 0) ?: 0,
            isWidth = true,
        )
        if (measured > 0) return measured
        return when (providerTier(widget)) {
            WidgetSizeTier.SMALL -> 150
            WidgetSizeTier.LARGE -> 320
            WidgetSizeTier.MEDIUM, null -> 320
        }
    }

    fun heightDp(widget: Int): Int {
        val options = runCatching {
            AppWidgetManager.getInstance(context).getAppWidgetOptions(widget)
        }.getOrNull()
        val measured = widgetAxisDp(
            portrait = context.resources.configuration.orientation != android.content.res.Configuration.ORIENTATION_LANDSCAPE,
            minVal = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0) ?: 0,
            maxVal = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0) ?: 0,
            isWidth = false,
        )
        if (measured > 0) return measured
        return when (providerTier(widget)) {
            WidgetSizeTier.SMALL -> 140
            WidgetSizeTier.LARGE -> 300
            WidgetSizeTier.MEDIUM, null -> 140
        }
    }

    fun sizeTier(widget: Int): WidgetSizeTier = widgetSizeTier(widthDp(widget), heightDp(widget))

    private fun bindingRecords(): List<Map<String, Any?>> = widgets().map { widget ->
        val config = ensureDefaultBinding(widget)
        val width = widthDp(widget)
        val height = heightDp(widget)
        linkedMapOf<String, Any?>(
            "widgetId" to widget,
            "widthDp" to width,
            "heightDp" to height,
            "sizeTier" to widgetSizeTier(width, height).code,
            "id" to config.optString("id"),
            "template" to config.optString("template", defaultTemplateFor(widget)),
            "period" to config.optString("period", "today"),
            "backgroundAlpha" to (config.optDouble("backgroundAlpha", 1.0).takeIf(Double::isFinite)
                ?.coerceIn(WidgetAppearance.MIN_ALPHA.toDouble(), 1.0) ?: 1.0),
        ).apply {
            config.str("window")?.let { put("window", it) }
            WidgetAppearance.from(config).color?.let { put("backgroundColor", String.format("#%06X", 0xFFFFFF and it)) }
        }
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
        val color = args["backgroundColor"]?.let {
            val value = it as? String ?: error("Invalid widget background color")
            require(Regex("^#[0-9a-fA-F]{6}$").matches(value)) { "Invalid widget background color" }
            value.uppercase()
        }
        val rawAlpha = args["backgroundAlpha"]?.let {
            (it as? Number)?.toDouble() ?: error("Invalid widget background opacity")
        } ?: 1.0
        require(rawAlpha.isFinite()) { "Invalid widget background opacity" }
        val config = JSONObject().put("id", id).put("template", template).put("period", period)
            .put("backgroundAlpha", rawAlpha.coerceIn(WidgetAppearance.MIN_ALPHA.toDouble(), 1.0))
        color?.let { config.put("backgroundColor", it) }
        if (!window.isNullOrBlank()) config.put("window", window)
        return widget to config
    }

    private fun saveBinding(arguments: Any?) {
        val (widget, config) = validatedBinding(arguments)
        preferences.edit().putString("widget.$widget", config.toString()).commit()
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

    fun register(
        messenger: BinaryMessenger,
        takeLink: () -> String? = { null },
        finished: (Boolean) -> Unit = {},
        requestLiveSync: ((Boolean) -> Boolean)? = null,
        batterySettingsOpener: (() -> Unit)? = null,
        isIgnoringBatteryOptimizations: (() -> Boolean)? = null,
    ): MethodChannel {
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
                        val result = synchronized(snapshotLock) {
                            when {
                                catalog.optJSONObject(id)?.optInt("version") != version -> "removed"
                                preferences.getString("snapshot.$id", null) != call.argument<String>("previous") -> "conflict"
                                else -> {
                                    val record = JSONObject(value)
                                    require(record.optInt("schemaVersion") == 1 && record.optString("instanceId") == id)
                                    preferences.edit().putString("snapshot.$id", value).apply()
                                    redraw(id); "saved"
                                }
                            }
                        }
                        reply.success(result)
                    }
                    "takeLink" -> reply.success(takeLink())
                    "boundIds" -> reply.success(boundGatewayIds())
                    "bindings" -> reply.success(bindingRecords())
                    "saveBinding" -> { saveBinding(call.arguments); reply.success(null) }
                    "previewBinding" -> {
                        val (widget, draft) = validatedBinding(call.arguments)
                        val width = call.argument<Int>("widthDp") ?: widthDp(widget)
                        val height = call.argument<Int>("heightDp") ?: heightDp(widget)
                        reply.success(widgetPreview(context, this, widget, draft, width, height))
                    }
                    "widgetPreferences" -> { saveWidgetPreferences(call.arguments); reply.success(null) }
                    "liveSyncState" -> reply.success(
                        mapOf(
                            "enabled" to isLiveSyncEnabled(),
                            "running" to WidgetLiveService.isRunning.get(),
                            "ignoringBatteryOptimizations" to (isIgnoringBatteryOptimizations?.invoke() ?: false),
                        ),
                    )
                    "setLiveSync" -> {
                        val enabled = call.arguments == true
                        setLiveSyncEnabled(enabled)
                        val active = requestLiveSync?.invoke(enabled) ?: run {
                            WidgetLiveService.syncState(context)
                            enabled
                        }
                        reply.success(active)
                    }
                    "openBatterySettings" -> {
                        batterySettingsOpener?.invoke()
                        reply.success(null)
                    }
                    "triggerRefresh" -> {
                        setRefreshing(true)
                        redraw()
                        MagpieWidgetProvider.ensurePeriodicRefresh(context)
                        MagpieWidgetProvider.enqueueRefresh(context, immediate = true)
                        reply.success(null)
                    }
                    "setAppForeground" -> {
                        WidgetLiveService.setAppForeground(context, call.arguments == true)
                        reply.success(null)
                    }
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
        internal const val LIVE_SYNC_KEY = "live_widget_sync"
        internal const val REFRESHING_UNTIL_KEY = "refreshing_until_ms"
        private val snapshotLock = Any()

        internal fun providerComponents(context: Context): List<ComponentName> = listOf(
            ComponentName(context, MagpieWidgetSmallProvider::class.java),
            ComponentName(context, MagpieWidgetProvider::class.java),
            ComponentName(context, MagpieWidgetLargeProvider::class.java),
        )
    }
}
