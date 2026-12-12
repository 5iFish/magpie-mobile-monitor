package com.magpie.mobilemonitor

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.View
import android.widget.FrameLayout
import java.io.ByteArrayOutputStream
import java.time.Instant
import kotlin.math.roundToInt
import org.json.JSONObject

// The launcher and the editor use the same RemoteViews and the same size budget.
// No preview installs a PendingIntent or commits the draft configuration.
internal fun widgetPreview(
    context: Context,
    store: WidgetStore,
    id: Int,
    config: JSONObject,
    widthDp: Int,
    heightDp: Int,
): ByteArray {
    val density = context.resources.displayMetrics.density
    val clampedWidth = widthDp.coerceIn(110, 480)
    val clampedHeight = heightDp.coerceIn(78, 420)
    val width = (clampedWidth * density).roundToInt()
    val height = (clampedHeight * density).roundToInt()
    val parent = FrameLayout(context)
    val v = MagpieWidgetProvider.viewsFor(
        context = context,
        widget = id,
        store = store,
        height = clampedHeight,
        now = Instant.now(),
        configuration = config,
        preview = true,
        width = clampedWidth,
    ).apply(context, parent)
    v.measure(
        View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
        View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY),
    )
    v.layout(0, 0, width, height)
    val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    return try {
        v.draw(Canvas(bitmap))
        ByteArrayOutputStream().use { out ->
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
            out.toByteArray()
        }
    } finally {
        bitmap.recycle()
    }
}
