package com.magpie.mobilemonitor

import java.time.Instant
import java.util.Locale

internal data class WidgetQuotaWindow(
    val account: String,
    val provider: String,
    val name: String,
    val windowName: String,
    val groupName: String?,
    val percent: Double?,
    val display: String?,
    val resetAt: Instant?,
)

internal data class WidgetQuotaReading(
    val period: String,
    val percent: Double?,
    val display: String?,
    val resetAt: Instant?,
) {
    val remaining: String get() = percent?.let(::widgetQuotaPercent) ?: display ?: "暂无读数"
    val label: String get() = "$period $remaining"
}

internal data class WidgetQuotaRow(val label: String, val readings: List<WidgetQuotaReading>)

private data class QuotaGroup(val provider: String, val group: String?)

private data class QuotaDimension(val group: QuotaGroup, val period: String, val paired: Boolean)

private data class GroupedWindow(
    val window: WidgetQuotaWindow,
    val group: QuotaGroup,
    val label: String,
    val period: String?,
    val windowLabel: String,
    val modelFallback: Boolean,
    val inferShortPeriod: Boolean,
    val isAgyGemini: Boolean,
) {
    val percent: Double? get() = window.percent?.takeIf { it.isFinite() && window.display != "不限量" }
}

private val agyProvider = Regex("(?:^|[^a-z0-9])(?:agy|antigravity)(?:$|[^a-z0-9])", RegexOption.IGNORE_CASE)
private val agyPrefix = Regex("^(?:agy|antigravity)\\s*[·:/-]\\s*", RegexOption.IGNORE_CASE)
private val agyClaudeGroup = Regex("^claude\\s*(?:&|/|and|\\+)\\s*(?:gpt(?:-oss)?|codex)(?: models)?$", RegexOption.IGNORE_CASE)
private val agyModel = Regex("(?:^|[ /:_-])(gemini|claude|gpt|codex|opus|sonnet|haiku)(?=$|[^a-z])", RegexOption.IGNORE_CASE)
private val chatGptName = Regex("\\bchatgpt\\b", RegexOption.IGNORE_CASE)
private val quotaHours = Regex("(?:([0-9]+)[ -]*(?:h|hours?|hrs?|小时)|five[ -]hours?)", RegexOption.IGNORE_CASE)
private val quotaDays = Regex("([0-9]+)[ -]*(?:d|days?|天|日)", RegexOption.IGNORE_CASE)
private val quotaWeeks = Regex("(?:1[ -]*)?(?:w|weeks?|weekly)|周|每周|本周|一周", RegexOption.IGNORE_CASE)

private fun quotaPeriod(name: String): String? {
    quotaHours.matchEntire(name)?.let { return "${it.groups[1]?.value ?: "5"}h" }
    quotaDays.matchEntire(name)?.let { return "${it.groupValues[1]}d" }
    return "7d".takeIf { quotaWeeks.matches(name) }
}

private fun agyGroup(name: String): String = when {
    name.equals("Gemini", ignoreCase = true) || name.equals("Gemini models", ignoreCase = true) -> "Gemini"
    agyClaudeGroup.matches(name) -> "Claude/Codex"
    else -> name
}

private fun groupWindow(window: WidgetQuotaWindow): GroupedWindow {
    val isAgy = agyProvider.containsMatchIn(window.provider) || agyProvider.containsMatchIn(window.name)
    val windowName = window.windowName.trim().let { if (isAgy) agyPrefix.replaceFirst(it, "") else it }
    val periodLabel = windowName.substringAfterLast('·').trim()
    val period = quotaPeriod(periodLabel)
    val prefix = windowName.substringBeforeLast('·', "").trim()
    val pool = window.groupName?.trim()?.takeIf(String::isNotEmpty)
        ?.let { if (isAgy) agyPrefix.replaceFirst(it, "") else it }
    val family = if (isAgy) agyModel.find(windowName)?.groupValues?.get(1) else null
    val modelLabel = family?.let { if (it.equals("gemini", ignoreCase = true)) "Gemini" else "Claude/Codex" }
    val supplier = when {
        isAgy -> "AGY"
        chatGptName.containsMatchIn(window.name) || window.provider.equals("chatgpt", ignoreCase = true) -> "ChatGPT"
        window.name.isNotBlank() && window.name != "账户" -> window.name
        else -> window.provider
    }
    val namedGroup = prefix.takeIf {
        period != null && it.isNotEmpty() && !it.equals(supplier, ignoreCase = true) &&
            !it.equals(window.name, ignoreCase = true) && !it.equals(window.provider, ignoreCase = true)
    }
    val groupName = (pool ?: namedGroup ?: modelLabel)?.let { if (isAgy) agyGroup(it) else it }
    val normalizedPrefix = if (isAgy) agyGroup(prefix) else prefix
    val isShared = groupName != null && period != null &&
        (prefix.isEmpty() || normalizedPrefix.equals(groupName, ignoreCase = true))
    val modelFallback = !isShared && (pool != null || modelLabel != null)
    return GroupedWindow(
        window,
        QuotaGroup(window.provider.trim().lowercase(Locale.ROOT), groupName?.trim()?.lowercase(Locale.ROOT)),
        listOfNotNull(supplier, groupName).joinToString(" · "),
        period,
        if (isShared) periodLabel else windowName,
        modelFallback,
        isAgy && modelLabel != null,
        isAgyGemini = isAgy && groupName == "Gemini",
    )
}

internal fun aggregateWidgetQuotas(windows: List<WidgetQuotaWindow>, followed: Set<String>): List<WidgetQuotaRow> {
    val grouped = windows.filter { it.account in followed }.map(::groupWindow)
    val agyGeminiGroups = grouped.filter { it.isAgyGemini }.mapTo(mutableSetOf()) { it.group }
    val reportedPeriods = grouped.filter { !it.modelFallback && it.period != null && it.window.resetAt != null }
        .groupBy { Triple(it.group, it.window.account, it.window.resetAt) }
    val dimensions = grouped.groupBy { entry ->
        val period = entry.period ?: if (entry.modelFallback && entry.inferShortPeriod) {
            val report = reportedPeriods[Triple(entry.group, entry.window.account, entry.window.resetAt)]
            report?.mapNotNull { it.period }?.distinct()?.singleOrNull() ?: "5h"
        } else {
            entry.windowLabel.ifEmpty { "额度" }
        }
        QuotaDimension(entry.group, period.lowercase(Locale.ROOT), period == "5h" || period == "7d")
    }
    // 多个账号已聚合为供应商与额度池；按身份排序而非读数，5h/7d 始终是一个父条目。
    return dimensions.entries.groupBy { (dimension, _) ->
        dimension.group to dimension.period.takeUnless { dimension.paired }
    }.entries.sortedWith(compareBy(
        { (identity, _) -> identity.first.provider.removePrefix("plugin:").removePrefix("plugin/") },
        { (identity, _) -> identity.first.provider },
        { (identity, _) -> if (identity.first in agyGeminiGroups) 0 else 1 },
        { (identity, _) -> identity.first.group.orEmpty() },
        { (identity, _) -> identity.second.orEmpty() },
    )).map { (_, row) ->
        val label = row.flatMap { it.value }.map { it.label }.minWith(compareBy(String::length, { it }))
        val readings = row.sortedWith(compareBy(
            { if (it.key.period == "5h") 0 else if (it.key.period == "7d") 1 else 2 },
            { it.key.period },
        )).map { (dimension, entries) ->
            // 共享池读数优先。同一账户的多个模型只贡献一次，避免按模型数量加权。
            val accounts = entries.groupBy { it.window.account }.values.map { account ->
                account.filterNot { it.modelFallback }.ifEmpty { account }
            }
            val percentages = accounts.mapNotNull { account -> account.mapNotNull { it.percent }.minOrNull() }
            val selected = accounts.flatten()
            val display = selected.map { it.window.display }.distinct().singleOrNull()
            WidgetQuotaReading(
                if (dimension.paired || entries.any { it.period != null }) dimension.period
                else entries.first().windowLabel.ifEmpty { "额度" },
                percentages.takeIf { it.isNotEmpty() }?.average(),
                display,
                selected.mapNotNull { it.window.resetAt }.minOrNull(),
            )
        }
        WidgetQuotaRow(label, readings)
    }
}
