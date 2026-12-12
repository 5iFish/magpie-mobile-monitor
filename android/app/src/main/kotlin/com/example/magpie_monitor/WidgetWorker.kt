package com.magpie.mobilemonitor

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.ServiceInfo
import android.os.Build
import androidx.work.CoroutineWorker
import androidx.work.ForegroundInfo
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

class WidgetWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
    override suspend fun doWork(): Result {
        val store = WidgetStore(applicationContext)
        if (store.widgets().isEmpty()) {
            store.setRefreshing(false)
            return Result.success()
        }
        return try {
            if (NativeWidgetRefresher.canUseNativeRefresh(applicationContext)) {
                val ok = NativeWidgetRefresher.refreshBoundGateways(applicationContext, store)
                if (ok) Result.success() else Result.retry()
            } else {
                runDartFallback(store)
            }
        } finally {
            store.setRefreshing(false)
            store.redraw()
        }
    }

    private suspend fun runDartFallback(store: WidgetStore): Result = withContext(Dispatchers.Main) {
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val engine = FlutterEngine(applicationContext)
        try {
            val done = CompletableDeferred<Boolean>()
            val messenger = engine.dartExecutor.binaryMessenger
            SecureStorage(applicationContext).register(messenger)
            store.register(messenger, finished = { done.complete(it) })
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "widgetBackground"),
            )
            if (withTimeoutOrNull(40_000) { done.await() } == true) Result.success() else Result.retry()
        } finally {
            engine.destroy()
        }
    }

    override suspend fun getForegroundInfo(): ForegroundInfo {
        val channelId = "magpie_widget_refresh"
        val manager = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(channelId) == null) {
            manager.createNotificationChannel(
                NotificationChannel(channelId, "桌面卡片刷新", NotificationManager.IMPORTANCE_LOW).apply {
                    setShowBadge(false)
                },
            )
        }
        val notification = Notification.Builder(applicationContext, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Magpie")
            .setContentText("正在刷新桌面卡片…")
            .setOngoing(true)
            .build()
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ForegroundInfo(4102, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            ForegroundInfo(4102, notification)
        }
    }
}
