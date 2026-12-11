package com.magpie.mobilemonitor

import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Test

class WidgetCountdownTest {
    @Test fun quotaResetUsesWholeDaysHoursAndMinutesWithoutShowingZeroMinutes() {
        val now = Instant.parse("2026-12-10T12:00:00Z")
        for ((seconds, text) in listOf(
            -1L to "即将重置", 0L to "即将重置", 1L to "1分", 3599L to "59分",
            3600L to "1小时0分", 86399L to "23小时59分", 86400L to "1天0小时",
            176400L to "2天1小时",
        )) {
            assertEquals("$seconds seconds until reset", text, widgetResetCountdown(now, now.plusSeconds(seconds)))
        }
    }
}
