package com.magpie.mobilemonitor

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class WidgetAppearanceTest {
    @Test fun oldBindingsKeepTheThemeDefaultAndOpaqueAppearance() {
        assertEquals(WidgetAppearance(null, 1f), WidgetAppearance.fromValues(null, null))
    }

    @Test fun validHexColorsAndOpacityAreNormalizedAndClamped() {
        assertEquals(
            WidgetAppearance(0xFF123456.toInt(), 0.6f),
            WidgetAppearance.fromValues("#123456", 0.6),
        )
        assertEquals(0.35f, WidgetAppearance.fromValues(null, -5).alpha)
        assertEquals(1f, WidgetAppearance.fromValues(null, 2).alpha)
    }

    @Test fun textColorAutomaticallyContrastsWithLightAndDarkCustomBackgrounds() {
        assertEquals(0xFF000000.toInt(), widgetAppearanceForeground(0xFFF5F2FF.toInt()))
        assertEquals(0xFFFFFFFF.toInt(), widgetAppearanceForeground(0xFF24232A.toInt()))
    }

    @Test fun invalidColorAndNonFiniteOpacityFallBackSafely() {
        val invalidColor = WidgetAppearance.fromValues("red", Double.NaN)
        assertNull(invalidColor.color)
        assertEquals(1f, invalidColor.alpha)
        assertNull(WidgetAppearance.fromValues("#12345g", null).color)
    }
}
