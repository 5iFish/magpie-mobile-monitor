package com.magpie.mobilemonitor

import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.ContentValues
import android.database.sqlite.SQLiteDatabase
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkInfo
import androidx.work.WorkManager
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.json.JSONObject
import java.io.Closeable
import java.io.IOException
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

class WidgetWorkerInstrumentedTest : IsolatedWidgetTest() {
    fun testOneTimeWorkerFetchesAndPublishesForARealBoundWidget() {
        val manager = WorkManager.getInstance(context)
        // Never refresh another host's widget, even in the disposable .testing app.
        assertTrue("Use the isolated test app without launcher widgets", store.widgets().isEmpty())
        // Binding the first widget also calls onEnabled. Its KEEP policy must not let a
        // periodic refresh produce the snapshot we're attributing to the one-time request.
        val held = PeriodicWorkRequestBuilder<WidgetWorker>(1, TimeUnit.DAYS).setInitialDelay(1, TimeUnit.DAYS).build()
        manager.enqueueUniquePeriodicWork("magpie-widgets", ExistingPeriodicWorkPolicy.KEEP, held).result.get(15, TimeUnit.SECONDS)
        try {
            assertEquals("Another refresh is already scheduled", WorkInfo.State.ENQUEUED,
                manager.getWorkInfoById(held.id).get(15, TimeUnit.SECONDS)?.state)
            val host = AppWidgetHost(context, 0x4d47)
            val widget = host.allocateAppWidgetId()
            try {
                val provider = ComponentName(context, MagpieWidgetProvider::class.java)
                assertTrue("Grant bind permission to com.magpie.mobilemonitor.testing on the emulator",
                    AppWidgetManager.getInstance(context).bindAppWidgetIdIfAllowed(widget, provider))
                catalog(firstId to account("Worker fixture"))
                store.preferences.edit().putString("widget.$widget", JSONObject().put("id", firstId)
                    .put("template", "tokens").put("period", "7d").toString()).apply()
                assertEquals(listOf(firstId), widgets("boundIds", null))
                // The real Dart entry point owns the SQLite schema. Let it open/migrate it
                // before inserting our gateway; don't manufacture a partial app database.
                runOnce(manager)
                assertNull(widgets("readSnapshot", mapOf("id" to firstId)))
                FixtureGateway().use { gateway -> refreshFixture(manager, gateway) }
            } finally {
                host.deleteAppWidgetId(widget)
                store.preferences.edit().remove("widget.$widget").apply()
            }
        } finally {
            manager.cancelWorkById(held.id).result.get(15, TimeUnit.SECONDS)
        }
    }

    private fun refreshFixture(manager: WorkManager, gateway: FixtureGateway) {
        val secretChannel = "magpie.mobile/secure-storage"
        val reference = "gateway:$firstId:1"
        SecureStorage(context).register(channels)
        channels.call(secretChannel, "write", mapOf("reference" to reference, "value" to gateway.bearer))
        try {
            val path = context.getDatabasePath("magpie_monitor.db")
            SQLiteDatabase.openDatabase(path.path, null, SQLiteDatabase.OPEN_READWRITE).use { db ->
                db.insertOrThrow("remote_instances", null, ContentValues().apply {
                    put("id", firstId); put("name", "Worker fixture"); put("address", gateway.address)
                    put("secret_reference", reference); put("secret_version", 1); put("position", 0)
                })
                try {
                    runOnce(manager)
                    val snapshot = store.snapshots(firstId)
                    assertEquals("No snapshot from the worker's loopback gateway", firstId, snapshot.optString("instanceId"))
                    assertEquals(1, snapshot.getInt("schemaVersion"))
                    assertEquals("fixture-provider", snapshot.getJSONObject("route").getString("provider"))
                    val periods = snapshot.getJSONObject("periods")
                    assertEquals(321, periods.getJSONObject("today").getInt("tokens"))
                    assertEquals(654, periods.getJSONObject("7d").getInt("tokens"))
                    val windows = snapshot.getJSONObject("windows")
                    val window = windows.getJSONObject(windows.keys().asSequence().single())
                    assertEquals(42.0, window.getDouble("remainingPercent"), 0.0)
                    assertEquals("Gemini", window.getString("groupName"))
                    assertFalse(snapshot.getJSONObject("quota").has("groupName"))
                } finally {
                    assertEquals(1, db.delete("remote_instances", "id = ?", arrayOf(firstId)))
                }
            }
        } finally {
            channels.call(secretChannel, "delete", mapOf("reference" to reference))
        }
    }

    private fun runOnce(manager: WorkManager) {
        val request = OneTimeWorkRequestBuilder<WidgetWorker>().build()
        manager.enqueue(request).result.get(15, TimeUnit.SECONDS)
        try {
            val info = runBlocking {
                withTimeout(90_000) {
                    manager.getWorkInfoByIdFlow(request.id).filterNotNull().first {
                        it.state.isFinished || (it.runAttemptCount > 0 && it.state == WorkInfo.State.ENQUEUED)
                    }
                }
            }
            assertEquals("Worker ${request.id} returned ${info.state} after ${info.runAttemptCount} attempt(s)",
                WorkInfo.State.SUCCEEDED, info.state)
        } finally {
            manager.cancelWorkById(request.id).result.get(15, TimeUnit.SECONDS)
        }
    }
}

// Only authenticated GETs to these four exact paths can contribute to the saved snapshot.
private class FixtureGateway : Closeable {
    val bearer = "widget-fixture-${UUID.randomUUID()}"
    private val server = ServerSocket(0, 8, InetAddress.getByName("127.0.0.1"))
    val address = "http://127.0.0.1:${server.localPort}"
    private val replies = mapOf(
        "/v1/magpie/route-events/snapshot" to """{"cursor":"test:1","active":1,"routes":[{"id":"a","agent":"fixture","provider":"fixture-provider","attempt":1,"phase":"responding"}]}""",
        "/v1/magpie/usage?period=today" to """{"period":"today","calls":1,"input":200,"output":100,"cache_read":15,"cache_write":6,"series":[]}""",
        "/v1/magpie/usage?period=7d" to """{"period":"7d","calls":2,"input":400,"output":200,"cache_read":40,"cache_write":14,"series":[]}""",
        "/v1/magpie/quotas?kept=1" to """{"data":[{"provider":"fixture-provider","name":"Fixture plan","windows":[{"name":"Weekly","pool":"Gemini","remaining":42}]}]}""",
    )
    private var error: IOException? = null
    private val listener = thread(name = "widget-fixture", isDaemon = true) {
        try {
            while (!server.isClosed) server.accept().use(::answer)
        } catch (e: IOException) {
            if (!server.isClosed) error = e
        }
    }

    private fun answer(socket: Socket) {
        socket.soTimeout = 5000
        val input = socket.getInputStream().bufferedReader(Charsets.US_ASCII)
        val request = input.readLine()?.split(' ') ?: return
        val headers = generateSequence { input.readLine() }.takeWhile { it.isNotEmpty() }
        val authorized = headers.toList().any {
            it.substringBefore(':').equals("Authorization", ignoreCase = true) && it.substringAfter(':').trim() == "Bearer $bearer"
        }
        val response = if (authorized && request.firstOrNull() == "GET") replies[request.getOrNull(1)] else null
        val body = (response ?: "{}").toByteArray(Charsets.UTF_8)
        val status = if (response != null) "200 OK" else "403 Forbidden"
        socket.getOutputStream().apply {
            write("HTTP/1.1 $status\r\nContent-Type: application/json\r\nContent-Length: ${body.size}\r\nConnection: close\r\n\r\n".toByteArray(Charsets.US_ASCII))
            write(body); flush()
        }
    }

    override fun close() {
        server.close()
        listener.join(10_000)
        check(!listener.isAlive) { "Widget fixture listener did not stop" }
        error?.let { throw it }
    }
}
