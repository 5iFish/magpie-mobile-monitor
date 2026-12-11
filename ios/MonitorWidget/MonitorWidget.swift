import SwiftUI
import WidgetKit

struct MonitorEntry: TimelineEntry {
    let date: Date
    let gateway: String
    let heading: String
    let value: String
    let detail: String
    let extra: String
    let observed: Date?
    let sourceObserved: Date?
    let startedAt: Date?
    let resetAt: Date?
    let link: URL?
}

struct MonitorProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MonitorEntry {
        MonitorEntry(date: .now, gateway: "Magpie", heading: "网关状态", value: "请选择网关", detail: "", extra: "", observed: nil, sourceObserved: nil, startedAt: nil, resetAt: nil, link: nil)
    }
    func snapshot(for configuration: MonitorConfiguration, in context: Context) async -> MonitorEntry { entry(configuration, at: .now) }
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
        let key = config.window?.id.split(separator: "/").last.map(String.init) ?? ""
        let window = (data["windows"] as? [String: [String: Any]])?[key] ?? [:]
        var observed = timestamp(data["routeObservedAt"])
        var sourceObserved: Date? = nil
        var startedAt: Date? = nil
        var resetAt: Date? = nil
        let heading: String, value: String
        var detail: String
        var extra = ""
        switch config.template {
        case .status:
            let activeCount = data["activeCount"] as? Int ?? 0
            heading = "网关状态"
            value = observed.map { date.timeIntervalSince($0) >= 900 ? "待更新" : "已连接" } ?? "等待读数"
            detail = activeCount > 0
                ? String(activeCount) + " 个请求处理中"
                : observed == nil ? "" : "现在空闲"
            let today = (data["periods"] as? [String: [String: Any]])?["today"]
            if let tokens = number(today?["tokens"]) { extra = "今日 Token \(tokens.formatted())" }
        case .browser:
            heading = "浏览器连接"; value = "远端未提供"; detail = "打开连接诊断"
        case .routes:
            let activeCount = data["activeCount"] as? Int ?? 0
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
        var link = URLComponents()
        link.scheme = "magpie-monitor"; link.host = "widget"; link.path = "/" + id
        link.queryItems = [URLQueryItem(name: "template", value: config.template.rawValue), URLQueryItem(name: "period", value: period)]
        return MonitorEntry(date: date, gateway: name ?? "Magpie", heading: heading, value: name == nil ? "请选择网关" : value, detail: detail, extra: extra, observed: observed, sourceObserved: sourceObserved, startedAt: startedAt, resetAt: resetAt, link: link.url)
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

struct ReadingView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MonitorEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(entry.gateway).lineLimit(1); Spacer(); Image(systemName: "waveform.path.ecg") }
                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Spacer(minLength: 2)
            Text(entry.heading).font(.caption)
            Text(entry.value).font(.system(family == .systemSmall ? .title2 : .largeTitle, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
            if !entry.detail.isEmpty { Text(entry.detail).font(.caption).lineLimit(family == .systemSmall ? 1 : 2) }
            if family != .systemSmall, let resetAt = entry.resetAt {
                HStack(spacing: 4) { Text("重置"); Text(resetAt, style: .timer) }
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            } else if family != .systemSmall && !entry.extra.isEmpty {
                Text(entry.extra).font(.caption).lineLimit(2)
            }
            if family != .systemSmall, let startedAt = entry.startedAt {
                HStack(spacing: 4) {
                    Text("已运行")
                    Text(startedAt, style: .timer)
                }
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            if family != .systemSmall, let sourceObserved = entry.sourceObserved {
                HStack(spacing: 4) {
                    Text("上游读取")
                    Text(sourceObserved, style: .relative)
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 2)
            if let at = entry.observed {
                HStack(spacing: 4) { Text(entry.date.timeIntervalSince(at) >= 900 ? "上次读数" : "更新于"); Text(at, style: .relative) }
                    .font(.caption2).foregroundStyle(.secondary)
            } else { Text("尚无快照").font(.caption2).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.background, for: .widget)
        .widgetURL(entry.link)
    }
}
@main
struct MonitorWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetData.kind, intent: MonitorConfiguration.self, provider: MonitorProvider()) { ReadingView(entry: $0) }
            .configurationDisplayName("Magpie 监控")
            .description("选择网关，查看路由、已结算用量和额度。")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
