package com.magpie.mobilemonitor

import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Test

class WidgetQuotaTest {
    private val early = Instant.parse("2026-12-12T03:00:00Z")
    private val late = early.plusSeconds(3600)

    @Test fun averagesFollowedAccountsAndUsesTheEarliestResetForEachPeriod() {
        val rows = aggregateWidgetQuotas(listOf(
            window("a", "5h", 12.0, late),
            window("b", "5 hours", 42.0, early),
            window("a", "Weekly", 68.0, early),
            window("b", "7 天", 80.0, late),
            window("c", "5 小时", 60.0),
            window("ignored", "5h", 0.0, early.minusSeconds(60)),
        ), setOf("a", "b", "c"))

        assertEquals(listOf(WidgetQuotaRow("ChatGPT", listOf(
            WidgetQuotaReading("5h", 38.0, null, early),
            WidgetQuotaReading("7d", 74.0, null, early),
        ))), rows)
    }

    @Test fun pairsWindowsWithinTheSameGroupAndKeepsIndependentGroupsSeparate() {
        val rows = aggregateWidgetQuotas(listOf(
            agy("a", "Antigravity · Gemini · 5h", 12.0),
            agy("a", "Gemini · 7 days", 68.0),
            agy("b", "5 小时", 32.0, group = "Gemini"),
            agy("b", "7d", 80.0, group = "Gemini"),
            agy("a", "Claude & GPT · 7 days", 55.0),
            agy("b", "每周", 65.0, group = "Claude/Codex"),
            agy("b", "Gemini 4 Argon · 5h", 35.0),
            window("a", "5h", 90.0, group = "Gemini"),
        ), setOf("a", "b"))

        assertEquals(listOf("AGY · Gemini", "AGY · Claude/Codex", "AGY · Gemini 4 Argon", "ChatGPT · Gemini"),
            rows.map(WidgetQuotaRow::label))
        assertEquals(mapOf(
            "AGY · Gemini" to listOf("5h 22%", "7d 74%"),
            "AGY · Gemini 4 Argon" to listOf("5h 35%"),
            "AGY · Claude/Codex" to listOf("7d 60%"),
            "ChatGPT · Gemini" to listOf("5h 90%"),
        ), rows.associate { it.label to it.readings.map(WidgetQuotaReading::label) })
    }

    @Test fun prioritizesGeminiOnlyWithinAgyRegardlessOfInputOrder() {
        val windows = listOf(
            window("b", "5h", 61.0, group = "Gemini"),
            agy("a", "7d", 66.0, late, "Claude/Codex"),
            agy("a", "5h", 100.0, group = "Claude & GPT"),
            agy("a", "7d", 42.0, early, "Gemini"),
            agy("a", "5h", 66.0, late, "Gemini models"),
            window("b", "7d", 80.0, group = "Claude/Codex"),
            window("c", "5h", 50.0).copy(provider = "abc", name = "ABC"),
        )
        val followed = setOf("a", "b", "c")
        val rows = aggregateWidgetQuotas(windows, followed)
        assertEquals(listOf("ABC", "AGY · Gemini", "AGY · Claude/Codex", "ChatGPT · Claude/Codex", "ChatGPT · Gemini"),
            rows.map(WidgetQuotaRow::label))
        assertEquals(rows, aggregateWidgetQuotas(windows.reversed(), followed))
        assertEquals(listOf(
            WidgetQuotaReading("5h", 66.0, null, late),
            WidgetQuotaReading("7d", 42.0, null, early),
        ), rows[1].readings)
    }

    @Test fun keepsOtherGroupsInOrderWithoutFollowedAgyGemini() {
        val rows = aggregateWidgetQuotas(listOf(
            agy("a", "5h", 10.0, group = "Gemini 4 Argon"),
            agy("ignored", "Gemini · 5h", 5.0),
            agy("a", "Claude & GPT · 7d", 84.0),
            agy("a", "5h", 99.0, group = "Basic"),
        ), setOf("a"))

        assertEquals(listOf("AGY · Basic", "AGY · Claude/Codex", "AGY · Gemini 4 Argon"),
            rows.map(WidgetQuotaRow::label))
    }

    @Test fun usesSharedPoolReadingsAndCountsEachAccountOnceWhenOnlyModelsAreAvailable() {
        val rows = aggregateWidgetQuotas(listOf(
            agy("a", "Gemini · 5h", 80.0, late, "Gemini"),
            agy("a", "Gemini Flash", 1.0, early, "Gemini"),
            agy("a", "Gemini · 7d", 70.0, late.plusSeconds(86400), "Gemini"),
            agy("a", "Gemini Flash Weekly", 2.0, late.plusSeconds(86400), "Gemini"),
            agy("b", "Gemini Flash", 20.0, early, "Gemini"),
            agy("b", "Gemini Pro", 40.0, late, "Gemini"),
        ), setOf("a", "b"))

        assertEquals(listOf(
            WidgetQuotaReading("5h", 50.0, null, early),
            WidgetQuotaReading("7d", 70.0, null, late.plusSeconds(86400)),
        ), rows.single().readings)
    }

    @Test fun preservesStandalonePeriodsAndIgnoresUnknownAndUnlimitedPercentages() {
        val rows = aggregateWidgetQuotas(listOf(
            window("a", "5h", 30.0, late),
            window("b", "5 hours", null),
            window("c", "5h", 100.0).copy(display = "不限量"),
            window("a", "Monthly", 82.0, late),
            window("b", "Monthly", 86.0, early),
            window("a", "Images", null).copy(display = "不限量"),
        ), setOf("a", "b", "c"))

        assertEquals(listOf("5h 30%", "Images 不限量", "Monthly 84%"), rows.map { it.readings.single().label })
        assertEquals(early, rows.single { it.readings.single().period == "Monthly" }.readings.single().resetAt)
    }

    @Test fun sortingUsesSupplierThenQuotaGroupAndNeverLiveUsage() {
        val input = listOf(
            window("account-b", "7 days", 1.0, early, "Plan B").copy(provider = "zeta", name = "Zeta"),
            window("account-a", "5h", 95.0, late, "Plan A").copy(provider = "alpha", name = "Alpha"),
            window("account-b", "5 hours", 22.0, early, "Plan B").copy(provider = "zeta", name = "Zeta"),
            window("account-b", "7d", 63.0, late, "Plan A").copy(provider = "alpha", name = "Alpha"),
            window("account-a", "5h", 12.0, early, "Plan B").copy(provider = "zeta", name = "Zeta"),
        )
        val first = aggregateWidgetQuotas(input, setOf("account-a", "account-b"))
        val changedLiveUsage = aggregateWidgetQuotas(
            input.reversed().map { it.copy(percent = it.percent?.let { value -> 100.0 - value }) },
            setOf("account-a", "account-b"),
        )

        assertEquals(listOf("Alpha · Plan A", "Zeta · Plan B"), first.map(WidgetQuotaRow::label))
        assertEquals(
            listOf(listOf("5h 95%", "7d 63%"), listOf("5h 17%", "7d 1%")),
            first.map { it.readings.map(WidgetQuotaReading::label) },
        )
        assertEquals(
            first.map { it.label to it.readings.map(WidgetQuotaReading::period) },
            changedLiveUsage.map { it.label to it.readings.map(WidgetQuotaReading::period) },
        )
    }

    @Test fun identicalLabelsNeverLetUnrelatedProviderGroupsInterleave() {
        val rows = aggregateWidgetQuotas(listOf(
            window("b", "7d", 1.0, group = "Z").copy(provider = "b", name = "Same"),
            window("a", "5h", 90.0, group = "Z").copy(provider = "a", name = "Same"),
            window("b", "5h", 20.0, group = "A").copy(provider = "b", name = "Same"),
            window("a", "7d", 80.0, group = "A").copy(provider = "a", name = "Same"),
        ), setOf("a", "b"))
        assertEquals(listOf("7d 80%", "5h 90%", "5h 20%", "7d 1%"),
            rows.map { it.readings.single().label })
    }

    @Test fun incompleteWindowGroupsStaySeparateAndKeepFiveHoursAheadOfSevenDays() {
        val rows = aggregateWidgetQuotas(listOf(
            window("a", "7 days", 60.0, group = "Plan B"),
            window("a", "5 hours", 40.0, group = "Plan A"),
        ), setOf("a"))

        assertEquals(listOf("ChatGPT · Plan A", "ChatGPT · Plan B"), rows.map(WidgetQuotaRow::label))
        assertEquals(listOf(listOf("5h 40%"), listOf("7d 60%")),
            rows.map { it.readings.map(WidgetQuotaReading::label) })
    }

    private fun window(
        account: String,
        name: String,
        percent: Double?,
        resetAt: Instant? = null,
        group: String? = null,
    ) = WidgetQuotaWindow(account, "codex", "ChatGPT Plus", name, group, percent, null, resetAt)

    private fun agy(
        account: String,
        name: String,
        percent: Double,
        resetAt: Instant? = null,
        group: String? = null,
    ) = window(account, name, percent, resetAt, group).copy(provider = "plugin/agy", name = "Google Antigravity")
}
