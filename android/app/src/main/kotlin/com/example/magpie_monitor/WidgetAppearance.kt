package com.magpie.mobilemonitor

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import org.json.JSONObject
import kotlin.math.roundToInt

internal data class WidgetAppearance(val color: Int?, val alpha: Float) {
    companion object {
        private val colorPattern = Regex("^#[0-9a-fA-F]{6}$")

        fun from(config: JSONObject): WidgetAppearance =
            fromValues(config.str("backgroundColor"), config.opt("backgroundAlpha") as? Number)

        fun fromValues(rawColor: String?, rawAlpha: Number?): WidgetAppearance {
            val color = rawColor?.takeIf(colorPattern::matches)
                ?.let { runCatching { (0xFF000000L or it.substring(1).toLong(16)).toInt() }.getOrNull() }
            val alpha = rawAlpha?.toDouble()?.takeIf(Double::isFinite)?.toFloat()
                ?.coerceIn(MIN_ALPHA, 1f) ?: 1f
            return WidgetAppearance(color, alpha)
        }

        const val MIN_ALPHA = 0.35f
    }
}

internal fun widgetAppearanceForeground(background: Int): Int {
    fun linear(component: Int): Double {
        val srgb = component / 255.0
        return if (srgb <= 0.04045) srgb / 12.92 else Math.pow((srgb + 0.055) / 1.055, 2.4)
    }
    val red = (background shr 16) and 0xFF
    val green = (background shr 8) and 0xFF
    val blue = background and 0xFF
    val luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    return if (luminance > 0.179) 0xFF000000.toInt() else 0xFFFFFFFF.toInt()
}

internal fun widgetBackgroundBitmap(
    density: Float,
    widthDp: Int,
    heightDp: Int,
    color: Int,
    alpha: Float,
): Bitmap {
    // 背景只含纯色与圆角，限制采样密度以减少 RemoteViews 的位图内存。
    val bitmapDensity = density.coerceAtMost(1.5f)
    val width = (widthDp.coerceAtLeast(1) * bitmapDensity).roundToInt().coerceAtLeast(1)
    val height = (heightDp.coerceAtLeast(1) * bitmapDensity).roundToInt().coerceAtLeast(1)
    val radius = 20f * bitmapDensity
    val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        val opacity = (alpha.coerceIn(WidgetAppearance.MIN_ALPHA, 1f) * 255).roundToInt().coerceIn(0, 255)
        this.color = Color.argb(opacity, Color.red(color), Color.green(color), Color.blue(color))
    }
    canvas.drawRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), radius, radius, paint)
    return bitmap
}
