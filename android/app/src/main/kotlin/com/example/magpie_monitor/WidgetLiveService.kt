package com.magpie.mobilemonitor

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URLEncoder
import java.nio.charset.StandardCharsets
import java.time.Instant
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import org.json.JSONObject

class WidgetLiveService : Service() {
    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var monitorJob: Job? = null
    private var screenReceiver: BroadcastReceiver? = null
    private val screenInteractive = AtomicBoolean(true)

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        isRunning.set(true)
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        screenInteractive.set(pm.isInteractive)
        ensureChannel()
        startAsForeground("正在同步桌面卡片…")
        registerScreenReceiver()
        restartLoops()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                WidgetStore(this).setLiveSyncEnabled(false)
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_REFRESH_NOW -> {
                serviceScope.launch {
                    val store = WidgetStore(applicationContext)
                    store.setRefreshing(true)
                    store.redraw()
                    try {
                        NativeWidgetRefresher.refreshBoundGateways(applicationContext, store)
                    } finally {
                        store.setRefreshing(false)
                        store.redraw()
                        updateNotification(store)
                    }
                }
                return START_STICKY
            }
            ACTION_STATE_CHANGED -> {
                val store = WidgetStore(this)
                if (!store.isLiveSyncEnabled() || store.widgets().isEmpty()) {
                    stopSelf()
                    return START_NOT_STICKY
                }
                restartLoops()
                return START_STICKY
            }
        }
        val store = WidgetStore(this)
        if (!store.isLiveSyncEnabled() || store.widgets().isEmpty()) {
            stopSelf()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        // Android 15+ dataSync foreground service quota reached; fall back cleanly to WorkManager.
        MagpieWidgetProvider.ensurePeriodicRefresh(applicationContext)
        stopSelf()
    }

    override fun onDestroy() {
        isRunning.set(false)
        monitorJob?.cancel()
        screenReceiver?.let { runCatching { unregisterReceiver(it) } }
        screenReceiver = null
        serviceScope.cancel()
        super.onDestroy()
    }

    private fun registerScreenReceiver() {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                when (intent.action) {
                    Intent.ACTION_SCREEN_OFF -> {
                        screenInteractive.set(false)
                        restartLoops()
                    }
                    Intent.ACTION_SCREEN_ON, Intent.ACTION_USER_PRESENT -> {
                        val wasOff = !screenInteractive.getAndSet(true)
                        if (wasOff || !appInForeground.get()) {
                            restartLoops()
                        }
                    }
                }
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, filter, RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(receiver, filter)
        }
        screenReceiver = receiver
    }

    private fun restartLoops() {
        monitorJob?.cancel()
        val store = WidgetStore(applicationContext)
        if (!store.isLiveSyncEnabled() || store.widgets().isEmpty()) {
            stopSelf()
            return
        }
        if (appInForeground.get()) {
            // App foreground engine already holds the live SSE stream and writes snapshots.
            updateNotification(store, overrideText = "应用前台实时同步中")
            return
        }
        if (!screenInteractive.get()) {
            // Screen off: pause live connections to conserve battery until unlock.
            updateNotification(store, overrideText = "息屏已暂停，亮屏自动同步")
            return
        }

        monitorJob = serviceScope.launch {
            val secrets = SecureStorage(applicationContext)
            val gateways = NativeWidgetRefresher.readBoundGateways(applicationContext, store)
            if (gateways.isEmpty()) {
                updateNotification(store, overrideText = "等待绑定网关与卡片")
                return@launch
            }

            // Immediate fresh sync when entering background or turning screen on.
            NativeWidgetRefresher.refreshBoundGateways(applicationContext, store)
            updateNotification(store)

            // Spawn one SSE route watcher per bound gateway (usually 1).
            for (gateway in gateways) {
                launch { runRouteSseLoop(store, secrets, gateway) }
            }

            // Periodic 60s usage & quota calibration while screen is interactive.
            while (isActive && !appInForeground.get() && screenInteractive.get()) {
                delay(USAGE_POLL_INTERVAL_MS)
                val currentGateways = NativeWidgetRefresher.readBoundGateways(applicationContext, store)
                if (currentGateways.isEmpty()) continue
                for (gateway in currentGateways) {
                    NativeWidgetRefresher.refreshGateway(store, secrets, gateway, includeRoute = false)
                }
                updateNotification(store)
            }
        }
    }

    private suspend fun runRouteSseLoop(
        store: WidgetStore,
        secrets: SecureStorage,
        gateway: GatewayRecord,
    ) {
        var backoffMs = 2_000L
        var cursor = ""
        val activeRoutes = LinkedHashMap<String, JSONObject>()
        var lastTimestampPushMs = 0L

        while (serviceScope.isActive && !appInForeground.get() && screenInteractive.get()) {
            val base = runCatching { NativeWidgetRefresher.gatewayBaseUri(gateway.address) }.getOrNull() ?: return
            val secret = if (gateway.secretReference.isEmpty()) {
                null
            } else {
                runCatching { secrets.readSecret(gateway.secretReference) }.getOrNull()
            }

            try {
                if (cursor.isEmpty()) {
                    val snapBody = NativeWidgetRefresher.httpGet(
                        NativeWidgetRefresher.endpointUri(base, "/v1/magpie/route-events/snapshot"),
                        secret,
                    )
                    if (snapBody == null) {
                        delay(backoffMs)
                        backoffMs = (backoffMs * 2).coerceAtMost(30_000L)
                        continue
                    }
                    val snap = JSONObject(snapBody)
                    cursor = snap.optString("cursor", "")
                    activeRoutes.clear()
                    val routesArr = snap.optJSONArray("routes")
                    if (routesArr != null) {
                        for (i in 0 until routesArr.length()) {
                            val r = routesArr.optJSONObject(i) ?: continue
                            val rid = r.optString("id", "")
                            if (rid.isNotEmpty()) activeRoutes[rid] = r
                        }
                    }
                    val activeCount = if (snap.has("active") && !snap.isNull("active")) {
                        snap.optInt("active", activeRoutes.size).coerceAtLeast(0)
                    } else {
                        activeRoutes.size
                    }
                    NativeWidgetRefresher.applyRouteState(
                        store = store,
                        gateway = gateway,
                        activeCount = activeCount,
                        activeRoute = activeRoutes.values.firstOrNull(),
                        observedAt = Instant.now(),
                    )
                    lastTimestampPushMs = System.currentTimeMillis()
                    updateNotification(store)
                }

                val encodedCursor = URLEncoder.encode(cursor, StandardCharsets.UTF_8.name())
                val sseUri = NativeWidgetRefresher.endpointUri(base, "/v1/magpie/route-events?after=$encodedCursor")
                var connection: HttpURLConnection? = null
                try {
                    connection = NativeWidgetRefresher.openSseConnection(sseUri, secret, readTimeoutMs = 45_000)
                    val code = connection.responseCode
                    if (code == 409) {
                        cursor = ""
                        continue
                    }
                    if (code !in 200..299) {
                        delay(backoffMs)
                        backoffMs = (backoffMs * 2).coerceAtMost(30_000L)
                        continue
                    }
                    backoffMs = 2_000L
                    BufferedReader(InputStreamReader(connection.inputStream, StandardCharsets.UTF_8)).use { reader ->
                        var eventName = "message"
                        var pendingId: String? = null
                        val dataLines = StringBuilder()

                        fun dispatch() {
                            val payload = dataLines.toString()
                            dataLines.setLength(0)
                            val ev = eventName
                            val evId = pendingId
                            eventName = "message"
                            pendingId = null

                            val now = Instant.now()
                            when (ev) {
                                "heartbeat" -> {
                                    val nowMs = System.currentTimeMillis()
                                    if (nowMs - lastTimestampPushMs >= 55_000L) {
                                        lastTimestampPushMs = nowMs
                                        NativeWidgetRefresher.applyRouteState(
                                            store = store,
                                            gateway = gateway,
                                            activeCount = activeRoutes.size,
                                            activeRoute = activeRoutes.values.firstOrNull(),
                                            observedAt = now,
                                        )
                                        updateNotification(store)
                                    }
                                }
                                "reset" -> {
                                    cursor = ""
                                    connection?.disconnect()
                                }
                                "route" -> {
                                    if (payload.isEmpty()) return
                                    val obj = runCatching { JSONObject(payload) }.getOrNull() ?: return
                                    val nextCursor = obj.optString("cursor", "").ifEmpty { evId.orEmpty() }
                                    if (nextCursor.isNotEmpty()) cursor = nextCursor
                                    val route = obj.optJSONObject("route") ?: return
                                    val rid = route.optString("id", "")
                                    if (rid.isEmpty()) return
                                    val phase = route.optString("phase", "started")
                                    val kind = obj.optString("kind", "")
                                    val finished = phase == "done" || phase == "dropped"
                                    if (finished) {
                                        activeRoutes.remove(rid)
                                    } else {
                                        activeRoutes[rid] = route
                                    }
                                    val activeCount = if (obj.has("active") && !obj.isNull("active")) {
                                        obj.optInt("active", activeRoutes.size).coerceAtLeast(0)
                                    } else {
                                        activeRoutes.size
                                    }
                                    NativeWidgetRefresher.applyRouteState(
                                        store = store,
                                        gateway = gateway,
                                        activeCount = activeCount,
                                        activeRoute = activeRoutes.values.firstOrNull(),
                                        observedAt = now,
                                    )
                                    lastTimestampPushMs = System.currentTimeMillis()
                                    updateNotification(store)
                                    if (kind == "request_finished" || phase == "done") {
                                        serviceScope.launch {
                                            delay(900)
                                            NativeWidgetRefresher.refreshGateway(
                                                store = store,
                                                secrets = secrets,
                                                gateway = gateway,
                                                includeRoute = false,
                                            )
                                            updateNotification(store)
                                        }
                                    }
                                }
                            }
                        }

                        while (serviceScope.isActive && !appInForeground.get() && screenInteractive.get()) {
                            val line = reader.readLine() ?: break
                            if (line.isEmpty()) {
                                dispatch()
                                if (cursor.isEmpty()) break
                                continue
                            }
                            if (line.startsWith(":")) continue
                            val colon = line.indexOf(':')
                            val field = if (colon < 0) line else line.substring(0, colon)
                            val value = if (colon < 0) "" else line.substring(colon + 1).removePrefix(" ")
                            when (field) {
                                "event" -> eventName = value
                                "id" -> pendingId = value
                                "data" -> {
                                    if (dataLines.isNotEmpty()) dataLines.append('\n')
                                    dataLines.append(value)
                                }
                            }
                        }
                    }
                } finally {
                    connection?.disconnect()
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                delay(backoffMs)
                backoffMs = (backoffMs * 2).coerceAtMost(30_000L)
            }
        }
    }

    private fun ensureChannel() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) == null) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "桌面卡片实时刷新",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "保持后台轻量同步，使桌面卡片实时更新路由、用量与额度"
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(text: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val openPending = PendingIntent.getActivity(
            this, 4100, openIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val refreshIntent = Intent(this, WidgetLiveService::class.java).setAction(ACTION_REFRESH_NOW)
        val refreshPending = PendingIntent.getService(
            this, 4101, refreshIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val stopIntent = Intent(this, WidgetLiveService::class.java).setAction(ACTION_STOP)
        val stopPending = PendingIntent.getService(
            this, 4102, stopIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Magpie 桌面实时同步")
            .setContentText(text)
            .setContentIntent(openPending)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .addAction(Notification.Action.Builder(null as Icon?, "立即刷新", refreshPending).build())
            .addAction(Notification.Action.Builder(null as Icon?, "停止", stopPending).build())
            .build()
    }

    private fun startAsForeground(text: String) {
        val notification = buildNotification(text)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun updateNotification(store: WidgetStore, overrideText: String? = null) {
        val text = overrideText ?: run {
            val id = store.boundGatewayIds().firstOrNull()
            val name = id?.let { store.catalog.optJSONObject(it)?.str("name") }
            val snap = id?.let { store.snapshots(it) }
            val active = snap?.optInt("activeCount", 0) ?: 0
            when {
                name == null -> "已启动，等待绑定网关"
                active > 0 -> "$name · $active 个请求处理中"
                else -> "$name · 已连接 · 现在空闲"
            }
        }
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(NOTIFICATION_ID, buildNotification(text))
    }

    companion object {
        private const val CHANNEL_ID = "magpie_widget_live_sync"
        private const val NOTIFICATION_ID = 4101
        private const val USAGE_POLL_INTERVAL_MS = 60_000L
        const val ACTION_STOP = "com.magpie.mobilemonitor.ACTION_STOP_LIVE_SYNC"
        const val ACTION_REFRESH_NOW = "com.magpie.mobilemonitor.ACTION_LIVE_REFRESH_NOW"
        const val ACTION_STATE_CHANGED = "com.magpie.mobilemonitor.ACTION_LIVE_STATE_CHANGED"

        internal val isRunning = AtomicBoolean(false)
        internal val appInForeground = AtomicBoolean(false)

        fun syncState(context: Context) {
            val appCtx = context.applicationContext
            val store = WidgetStore(appCtx)
            if (store.isLiveSyncEnabled() && store.widgets().isNotEmpty()) {
                val intent = Intent(appCtx, WidgetLiveService::class.java).setAction(ACTION_STATE_CHANGED)
                runCatching {
                    if (isRunning.get()) {
                        appCtx.startService(intent)
                    } else {
                        appCtx.startForegroundService(intent)
                    }
                }
            } else if (isRunning.get()) {
                appCtx.stopService(Intent(appCtx, WidgetLiveService::class.java))
            }
        }

        fun setAppForeground(context: Context, foreground: Boolean) {
            val changed = appInForeground.getAndSet(foreground) != foreground
            val store = WidgetStore(context.applicationContext)
            if (store.isLiveSyncEnabled() && store.widgets().isNotEmpty()) {
                if (changed || !isRunning.get()) syncState(context)
            } else if (!foreground && store.widgets().isNotEmpty()) {
                // Ensure periodic schedule is intact and run a lightweight native sync on exit.
                MagpieWidgetProvider.ensurePeriodicRefresh(context.applicationContext)
                MagpieWidgetProvider.enqueueRefresh(context.applicationContext, immediate = true)
            }
        }
    }
}
