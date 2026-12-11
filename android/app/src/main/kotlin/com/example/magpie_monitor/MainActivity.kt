package com.magpie.mobilemonitor

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pending: String? = null
    private var widgets: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        SecureStorage(this).register(messenger)
        pending = widgetLink(intent)
        widgets = WidgetStore(this).register(messenger, takeLink = { pending.also { pending = null } })
    }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        widgetLink(intent)?.let { pending = it; widgets?.invokeMethod("linkAvailable", null) }
    }
    private fun widgetLink(intent: Intent?) = intent?.data?.takeIf { it.scheme == "magpie-monitor" && it.host == "widget" }?.toString()
}
