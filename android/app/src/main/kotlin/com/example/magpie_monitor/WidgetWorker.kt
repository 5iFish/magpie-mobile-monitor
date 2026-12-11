package com.magpie.mobilemonitor

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

class WidgetWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
    override suspend fun doWork(): Result = withContext(Dispatchers.Main) {
        val store = WidgetStore(applicationContext)
        if (store.widgets().isEmpty()) return@withContext Result.success()
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val engine = FlutterEngine(applicationContext)
        try {
            val done = CompletableDeferred<Boolean>()
            val messenger = engine.dartExecutor.binaryMessenger
            SecureStorage(applicationContext).register(messenger)
            store.register(messenger, finished = { done.complete(it) })
            engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "widgetBackground"))
            if (withTimeoutOrNull(40_000) { done.await() } == true) Result.success() else Result.retry()
        } finally { engine.destroy(); store.redraw() }
    }
}
