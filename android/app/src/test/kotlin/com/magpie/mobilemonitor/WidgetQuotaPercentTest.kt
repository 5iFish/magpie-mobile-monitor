package com.magpie.mobilemonitor

import org.junit.Assert.assertEquals
import org.junit.Test

class WidgetQuotaPercentTest {
    @Test fun largerFontsAndSmallerWidgetsShowFewerSuppliers() {
        assertEquals(1, widgetQuotaItemCapacity(78))
        assertEquals(2, widgetQuotaItemCapacity(120))
        assertEquals(1, widgetQuotaItemCapacity(120, 2f))
        assertEquals(5, widgetQuotaItemCapacity(260))
    }

    @Test fun numericReadingsRoundToTheNearestWholePercentLikeTheApp() {
        assertEquals("17%", widgetQuotaPercent(17.49))
        assertEquals("18%", widgetQuotaPercent(17.5))
        assertEquals("0%", widgetQuotaPercent(-0.1))
        assertEquals("-1%", widgetQuotaPercent(-0.5))
    }

    @Test fun sizeTierAndOverviewQuotaCapacityMatchSmallMediumAndLargeCards() {
        assertEquals(WidgetSizeTier.SMALL, widgetSizeTier(150, 140))
        assertEquals(WidgetSizeTier.MEDIUM, widgetSizeTier(320, 140))
        assertEquals(WidgetSizeTier.LARGE, widgetSizeTier(320, 300))

        assertEquals(1, widgetOverviewQuotaCapacity(WidgetSizeTier.SMALL, activeRoute = false, height = 140))
        assertEquals(2, widgetOverviewQuotaCapacity(WidgetSizeTier.MEDIUM, activeRoute = false, height = 120))
        assertEquals(3, widgetOverviewQuotaCapacity(WidgetSizeTier.MEDIUM, activeRoute = false, height = 140))
        assertEquals(3, widgetOverviewQuotaCapacity(WidgetSizeTier.LARGE, activeRoute = true, height = 300))
        assertEquals(4, widgetOverviewQuotaCapacity(WidgetSizeTier.LARGE, activeRoute = false, height = 300))
        assertEquals(5, widgetOverviewQuotaCapacity(WidgetSizeTier.LARGE, activeRoute = false, height = 340))

        assertEquals("1.28M", formatWidgetTokens(1_280_000L))
        assertEquals("12.3M", formatWidgetTokens(12_300_000L))
    }

    @Test fun routeCanvasHeightStaysProportionalAndAvoidsTallCellWhitespace() {
        // Portrait narrow-tall 4x4 cell (e.g. 225dp x 520dp, content width 197dp):
        // canvas height tracks the 300:84 route vector ratio instead of consuming leftover height.
        val narrowTall = widgetRouteCanvasHeightDp(
            widthDp = 197,
            heightDp = 520,
            largeOverview = true,
            showStations = true,
        )
        assertEquals(55, narrowTall)

        // Standard 4x4 cell (320dp x 300dp, content width 292dp):
        val standardLarge = widgetRouteCanvasHeightDp(
            widthDp = 292,
            heightDp = 300,
            largeOverview = true,
            showStations = true,
        )
        assertEquals(72, standardLarge)

        // Wide 4x4 cell caps cleanly at 72dp.
        val wideLarge = widgetRouteCanvasHeightDp(
            widthDp = 380,
            heightDp = 340,
            largeOverview = true,
            showStations = true,
        )
        assertEquals(72, wideLarge)

        // Compact routes card fits within host height without clipping.
        val smallRoute = widgetRouteCanvasHeightDp(
            widthDp = 126,
            heightDp = 78,
            largeOverview = false,
            showStations = false,
        )
        assertEquals(40, smallRoute)

        // Portrait reads MIN_WIDTH and MAX_HEIGHT; landscape reads MAX_WIDTH and MIN_HEIGHT.
        assertEquals(225, widgetAxisDp(portrait = true, minVal = 225, maxVal = 400, isWidth = true))
        assertEquals(520, widgetAxisDp(portrait = true, minVal = 250, maxVal = 520, isWidth = false))
        assertEquals(400, widgetAxisDp(portrait = false, minVal = 225, maxVal = 400, isWidth = true))
        assertEquals(250, widgetAxisDp(portrait = false, minVal = 250, maxVal = 520, isWidth = false))
        assertEquals(250, widgetAxisDp(portrait = true, minVal = 250, maxVal = 0, isWidth = false))
    }
}
