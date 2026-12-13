package com.magpie.mobilemonitor

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class MainActivity : FlutterActivity() {
    private var pending: String? = null
    private var widgets: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        SecureStorage(this).register(messenger)
        MethodChannel(messenger, "magpie.mobile/platform").setMethodCallHandler { call, reply ->
            if (call.method == "timeZone") reply.success(TimeZone.getDefault().id)
            else reply.notImplemented()
        }
        pending = widgetLink(intent)
        widgets = WidgetStore(this).register(
            messenger = messenger,
            takeLink = { pending.also { pending = null } },
            requestLiveSync = { enabled -> handleLiveSyncToggle(enabled) },
            batterySettingsOpener = { openBatteryOptimizationSettings() },
            isIgnoringBatteryOptimizations = { isIgnoringBatteryOptimizations() },
        )
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        widgetLink(intent)?.let { pending = it; widgets?.invokeMethod("linkAvailable", null) }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_POST_NOTIFICATIONS) {
            WidgetLiveService.syncState(this)
        }
    }

    private fun handleLiveSyncToggle(enabled: Boolean): Boolean {
        if (enabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_POST_NOTIFICATIONS)
            }
        }
        WidgetLiveService.syncState(this)
        return enabled
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    private fun openBatteryOptimizationSettings() {
        val direct = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
        val appDetails = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", packageName, null),
        )
        runCatching { startActivity(direct) }.onFailure {
            runCatching { startActivity(appDetails) }
        }
    }

    private fun widgetLink(intent: Intent?) =
        intent?.data?.takeIf { it.scheme == "magpie-monitor" && it.host == "widget" }?.toString()

    companion object {
        private const val REQ_POST_NOTIFICATIONS = 4109
    }
}
