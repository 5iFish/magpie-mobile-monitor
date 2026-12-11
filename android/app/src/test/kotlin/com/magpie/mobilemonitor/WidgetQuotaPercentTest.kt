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
}
