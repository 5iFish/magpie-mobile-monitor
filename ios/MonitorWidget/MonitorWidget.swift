import SwiftUI
import WidgetKit

struct FollowedQuotaItem: Identifiable {
    let id: String
    let label: String
    let remaining: String
    let percent: Double?
    let resetAt: Date?
    let unlimited: Bool
}

struct MonitorEntry: TimelineEntry {
    let date: Date
    let gatewayId: String
    let gateway: String
    let template: MonitorTemplate
    let heading: String
    let value: String
    let detail: String
    let extra: String
    let activeCount: Int
    let routeProvider: String?
    let routeAgent: String?
    let routeModel: String?
    let todayTokens: Int64?
    let todayCalls: Int64?
    let quotas: [FollowedQuotaItem]
    let hasFollowing: Bool
    let maxQuotaItems: Int
    let observed: Date?
    let sourceObserved: Date?
    let startedAt: Date?
    let resetAt: Date?
    let link: URL?
}

struct MonitorProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MonitorEntry {
        MonitorEntry(
            date: .now, gatewayId: "", gateway: "Magpie", template: .overview,
            heading: "综合监控", value: "请选择网关", detail: "", extra: "",
            activeCount: 0, routeProvider: nil, routeAgent: nil, routeModel: nil,
            todayTokens: nil, todayCalls: nil, quotas: [], hasFollowing: false,
            maxQuotaItems: 3, observed: nil, sourceObserved: nil, startedAt: nil,
            resetAt: nil, link: nil
        )
    }
    func snapshot(for configuration: MonitorConfiguration, in context: Context) async -> MonitorEntry {
        entry(configuration, at: .now)
    }
    func timeline(for configuration: MonitorConfiguration, in context: Context) async -> Timeline<MonitorEntry> {
        let now = Date.now
        let first = entry(configuration, at: now)
        var entries = [first]
        if let staleAt = first.observed?.addingTimeInterval(900), staleAt > now {
            entries.append(entry(configuration, at: staleAt))
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(1800)))
    }

    private func entry(_ config: MonitorConfiguration, at date: Date) -> MonitorEntry {
        let id = config.gateway?.id ?? ""
        let name = WidgetData.catalog[id]?["name"] as? String
        let data = WidgetData.snapshot(id)
        let route = data["route"] as? [String: Any] ?? [:]
        let period = config.period == .week ? "7d" : "today"
        let usage = (data["periods"] as? [String: [String: Any]])?[period] ?? [:]
        let today = (data["periods"] as? [String: [String: Any]])?["today"] ?? [:]
        let key = config.window?.id.split(separator: "/").last.map(String.init) ?? ""
        let window = (data["windows"] as? [String: [String: Any]])?[key] ?? [:]
        let prefs = WidgetData.widgetPreferences
        let maxQuotaItems = max(1, min(5, prefs["maxQuotaItems"] as? Int ?? 3))
        let followedMap = prefs["followed"] as? [String: [String]] ?? [:]
        let followedAccounts = Set((followedMap[id] ?? []).filter { !$0.isEmpty })
        let quotas = followedQuotaItems(snapshot: data, accounts: followedAccounts)

        var observed = timestamp(data["routeObservedAt"])
        var sourceObserved: Date? = nil
        var startedAt: Date? = nil
        var resetAt: Date? = nil
        let activeCount = data["activeCount"] as? Int ?? 0
        let heading: String, value: String
        var detail: String
        var extra = ""

        switch config.template {
        case .overview:
            heading = activeCount > 0 ? "\(activeCount) 个请求处理中" : (observed == nil ? "等待读数" : "空闲")
            value = number(today["tokens"])?.formatted() ?? "—"
            detail = [
                route["agent"] as? String,
                route["provider"] as? String,
                route["model"] as? String,
            ].compactMap { $0 }.joined(separator: " · ")
            if let calls = number(today["calls"]) {
                extra = "\(calls) 次请求 · 已结算"
            }
            startedAt = activeCount > 0 ? timestamp(route["startedAt"]) : nil
            observed = [observed, timestamp(today["at"]), timestamp(data["quotaObservedAt"])].compactMap { $0 }.max()
        case .status:
            heading = "网关状态"
            value = observed.map { date.timeIntervalSince($0) >= 900 ? "待更新" : "已连接" } ?? "等待读数"
            detail = activeCount > 0
                ? String(activeCount) + " 个请求处理中"
                : observed == nil ? "" : "现在空闲"
            if let tokens = number(today["tokens"]) { extra = "今日 Token \(tokens.formatted())" }
        case .browser:
            heading = "浏览器连接"; value = "远端未提供"; detail = "打开连接诊断"
        case .routes:
            heading = "路由"
            value = route["provider"] as? String ?? (activeCount > 0 ? "有请求处理中" : observed == nil ? "等待读数" : "现在空闲")
            detail = [
                route["agent"] as? String,
                route["model"] as? String,
                activeCount > 1 ? String(activeCount) + " 个请求处理中" : nil,
            ].compactMap { $0 }.joined(separator: " · ")
            if detail.isEmpty && activeCount > 0 { detail = "请求处理中" }
            extra = route["fallback"] as? Bool == true ? "已回退" : route["phase"] as? String ?? ""
            startedAt = timestamp(route["startedAt"])
        case .tokens:
            heading = config.period == .week ? "近七天 Token" : "今日 Token"
            value = number(usage["tokens"])?.formatted() ?? "—"
            detail = number(usage["calls"]).map { "\($0) 次请求 · 已结算" } ?? "等待网关汇总"
            let parts = [
                number(usage["input"]).map { "输入 \($0.formatted())" },
                number(usage["output"]).map { "输出 \($0.formatted())" },
                number(usage["cache"]).map { "缓存 \($0.formatted())" },
                number(data["settledTokens"]).map { "最近一笔 \($0.formatted())" },
            ].compactMap { $0 }
            extra = parts.joined(separator: " · ")
            observed = timestamp(usage["at"])
        case .quota:
            heading = "额度"
            value = window["display"] as? String ?? (window["remainingPercent"] as? Double).map { "\(Int($0.rounded()))%" } ?? "暂无读数"
            detail = [window["name"] as? String, window["windowName"] as? String].compactMap { $0 }.joined(separator: " · ")
            resetAt = timestamp(window["resetAt"])
            sourceObserved = timestamp(window["sourceAt"])
            observed = timestamp(data["quotaObservedAt"])
        }

        return MonitorEntry(
            date: date,
            gatewayId: id,
            gateway: name ?? "Magpie",
            template: config.template,
            heading: heading,
            value: name == nil ? "请选择网关" : value,
            detail: detail,
            extra: extra,
            activeCount: activeCount,
            routeProvider: route["provider"] as? String,
            routeAgent: route["agent"] as? String,
            routeModel: route["model"] as? String,
            todayTokens: number(today["tokens"]),
            todayCalls: number(today["calls"]),
            quotas: quotas,
            hasFollowing: !followedAccounts.isEmpty,
            maxQuotaItems: maxQuotaItems,
            observed: observed,
            sourceObserved: sourceObserved,
            startedAt: startedAt,
            resetAt: resetAt,
            link: widgetLink(gatewayId: id, template: config.template.rawValue, period: period)
        )
    }

    private func followedQuotaItems(snapshot: [String: Any], accounts: Set<String>) -> [FollowedQuotaItem] {
        guard !accounts.isEmpty, let windows = snapshot["windows"] as? [String: [String: Any]] else { return [] }
        var byProvider: [String: FollowedQuotaItem] = [:]
        for (key, win) in windows {
            guard let supplierKey = win["supplierKey"] as? String, accounts.contains(supplierKey) else { continue }
            guard let provider = (win["provider"] as? String) ?? (win["name"] as? String), !provider.isEmpty else { continue }
            let name = (win["name"] as? String) ?? provider
            let label = [name, win["windowName"] as? String].compactMap { $0 }.joined(separator: " · ")
            let pct = (win["remainingPercent"] as? NSNumber)?.doubleValue
            let display = win["display"] as? String
            let unlimited = display == "不限量"
            let remaining = display ?? pct.map { "\(Int($0.rounded()))%" } ?? "暂无读数"
            let item = FollowedQuotaItem(
                id: key, label: label, remaining: remaining, percent: pct,
                resetAt: timestamp(win["resetAt"]), unlimited: unlimited
            )
            if let prev = byProvider[provider] {
                let left = item.percent ?? .infinity
                let right = prev.percent ?? .infinity
                if left < right || (left == right && item.label < prev.label) {
                    byProvider[provider] = item
                }
            } else {
                byProvider[provider] = item
            }
        }
        return byProvider.values.sorted {
            let l = $0.percent ?? .infinity
            let r = $1.percent ?? .infinity
            return l == r ? $0.label < $1.label : l < r
        }
    }

    private func timestamp(_ raw: Any?) -> Date? {
        guard let value = raw as? String else { return nil }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return parser.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    private func number(_ raw: Any?) -> Int64? {
        (raw as? NSNumber)?.int64Value
    }
}

private func widgetLink(gatewayId: String, template: String? = nil, period: String? = nil, action: String? = nil) -> URL? {
    var link = URLComponents()
    link.scheme = "magpie-monitor"
    link.host = "widget"
    link.path = "/" + gatewayId
    var items: [URLQueryItem] = []
    if let template { items.append(URLQueryItem(name: "template", value: template)) }
    if let period { items.append(URLQueryItem(name: "period", value: period)) }
    if let action { items.append(URLQueryItem(name: "action", value: action)) }
    link.queryItems = items
    return link.url
}

private struct QuotaProgressRow: View {
    let item: FollowedQuotaItem
    let showReset: Bool

    private var tint: Color {
        guard let pct = item.percent, !item.unlimited else { return .secondary }
        if pct <= 5 { return .red }
        if pct <= 20 { return .orange }
        return .indigo
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(item.label).font(.caption2).lineLimit(1)
                Spacer(minLength: 4)
                if showReset, let resetAt = item.resetAt, resetAt > .now {
                    Text(resetAt, style: .relative).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(item.remaining).font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(tint)
            }
            if let pct = item.percent, !item.unlimited {
                ProgressView(value: min(max(pct, 0), 100), total: 100)
                    .tint(tint)
            }
        }
    }
}

struct ReadingView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MonitorEntry

    var body: some View {
        Group {
            if entry.template == .overview && !entry.gatewayId.isEmpty && family == .systemMedium {
                mediumOverview
            } else if entry.template == .overview && !entry.gatewayId.isEmpty && family == .systemLarge {
                largeOverview
            } else {
                standardView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(.background, for: .widget)
        .widgetURL(entry.link)
    }

    private var mediumOverview: some View {
        VStack(alignment: .leading, spacing: 6) {
            headerRow
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    if entry.activeCount > 0 {
                        Text(entry.routeProvider ?? "处理中").font(.headline).lineLimit(1)
                        Text(entry.detail.isEmpty ? "请求处理中" : entry.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        if let tokens = entry.todayTokens {
                            Text("今日 \(tokens.formatted())").font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                        }
                    } else {
                        Text("今日 Token").font(.caption2).foregroundStyle(.secondary)
                        Text(entry.value).font(.title2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        if !entry.extra.isEmpty {
                            Text(entry.extra).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    Text("关注额度").font(.caption2).foregroundStyle(.secondary)
                    let rows = Array(entry.quotas.prefix(min(entry.maxQuotaItems, 2)))
                    if rows.isEmpty {
                        Text(entry.hasFollowing ? "暂无读数" : "在 Magpie 中关注额度")
                            .font(.caption2).foregroundStyle(.indigo)
                    } else {
                        ForEach(rows) { QuotaProgressRow(item: $0, showReset: false) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            footerRow
        }
    }

    private var largeOverview: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow
            VStack(alignment: .leading, spacing: 3) {
                if entry.activeCount > 0 {
                    Text("\(entry.routeAgent ?? "Agent") → Magpie → \(entry.routeProvider ?? "上游")")
                        .font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(entry.detail.isEmpty ? "请求处理中" : entry.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text("现在空闲 · 点击查看最近路由").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("今日 Token").font(.caption2).foregroundStyle(.secondary)
                    Text(entry.value).font(.title3.weight(.semibold)).monospacedDigit()
                }
                Spacer()
                if !entry.extra.isEmpty {
                    Text(entry.extra).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(8)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("关注的供应商额度").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    if !entry.quotas.isEmpty {
                        Text("\(entry.quotas.count) 家").font(.caption2).foregroundStyle(.indigo)
                    }
                }
                let limit = min(entry.maxQuotaItems, entry.activeCount > 0 ? 4 : 5)
                let rows = Array(entry.quotas.prefix(limit))
                if rows.isEmpty {
                    Text(entry.hasFollowing ? "关注的额度暂无读数" : "在 Magpie 中关注额度")
                        .font(.caption).foregroundStyle(.indigo)
                } else {
                    ForEach(rows) { QuotaProgressRow(item: $0, showReset: true) }
                }
            }
            Spacer(minLength: 0)
            footerRow
        }
    }

    private var standardView: some View {
        VStack(alignment: .leading, spacing: 5) {
            headerRow
            Spacer(minLength: 2)
            Text(entry.heading).font(.caption)
            if entry.template == .quota && !entry.quotas.isEmpty {
                let rows = Array(entry.quotas.prefix(min(entry.maxQuotaItems, family == .systemSmall ? 2 : 4)))
                ForEach(rows) { QuotaProgressRow(item: $0, showReset: family != .systemSmall) }
            } else {
                Text(entry.value)
                    .font(.system(family == .systemSmall ? .title2 : .largeTitle, weight: .medium))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                if !entry.detail.isEmpty { Text(entry.detail).font(.caption).lineLimit(family == .systemSmall ? 1 : 2) }
                if family != .systemSmall, let resetAt = entry.resetAt {
                    HStack(spacing: 4) { Text("重置"); Text(resetAt, style: .timer) }
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                } else if family != .systemSmall && !entry.extra.isEmpty {
                    Text(entry.extra).font(.caption).lineLimit(2)
                }
                if family != .systemSmall, let startedAt = entry.startedAt {
                    HStack(spacing: 4) { Text("已运行"); Text(startedAt, style: .timer) }
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                if family != .systemSmall, let sourceObserved = entry.sourceObserved {
                    HStack(spacing: 4) { Text("上游读取"); Text(sourceObserved, style: .relative) }
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 2)
            footerRow
        }
    }

    private var headerRow: some View {
        HStack {
            Text(entry.gateway).lineLimit(1)
            Spacer()
            if let startedAt = entry.startedAt, entry.activeCount > 0 {
                Text(startedAt, style: .timer).monospacedDigit().foregroundStyle(.indigo)
            } else {
                Image(systemName: "waveform.path.ecg")
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
    }

    private var footerRow: some View {
        Group {
            if let at = entry.observed {
                HStack(spacing: 4) {
                    Text(entry.date.timeIntervalSince(at) >= 900 ? "上次读数" : "更新于")
                    Text(at, style: .relative)
                }
                .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("尚无快照").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

@main
struct MonitorWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetData.kind, intent: MonitorConfiguration.self, provider: MonitorProvider()) { ReadingView(entry: $0) }
            .configurationDisplayName("Magpie 监控")
            .description("选择网关，查看综合监控、路由、已结算用量和关注额度。")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
