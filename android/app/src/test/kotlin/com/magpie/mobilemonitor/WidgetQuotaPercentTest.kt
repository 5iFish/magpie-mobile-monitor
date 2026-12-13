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
}
