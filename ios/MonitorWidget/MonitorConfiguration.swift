import AppIntents
import Foundation
import WidgetKit

enum WidgetData {
    static let group = "group.com.magpie.mobilemonitor"
    static let kind = "MagpieMonitor"
    static var defaults: UserDefaults? { UserDefaults(suiteName: group) }
    static var catalog: [String: [String: Any]] { defaults?.dictionary(forKey: "catalog") as? [String: [String: Any]] ?? [:] }
    static func snapshot(_ id: String) -> [String: Any] {
        guard catalog[id] != nil, let raw = defaults?.string(forKey: "snapshot." + id),
              let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["schemaVersion"] as? Int == 1, object["instanceId"] as? String == id else { return [:] }
        return object
    }
    static var widgetPreferences: [String: Any] {
        guard let raw = defaults?.string(forKey: "widget_preferences"),
              let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object
    }
}

struct GatewayEntity: AppEntity {
    let id: String
    let name: String
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "网关"
    static var defaultQuery = GatewayQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}
struct GatewayQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [GatewayEntity] {
        identifiers.compactMap { id in WidgetData.catalog[id].map { GatewayEntity(id: id, name: $0["name"] as? String ?? "Magpie") } }
    }
    func suggestedEntities() async throws -> [GatewayEntity] { try await entities(for: WidgetData.catalog.keys.sorted()) }
}

struct WindowEntity: AppEntity {
    let id: String
    let name: String
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "额度窗口"
    static var defaultQuery = WindowQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}
struct WindowQuery: EntityQuery {
    @IntentParameterDependency<MonitorConfiguration>(\.$gateway) var configuration
    func windows(_ gateway: String) -> [WindowEntity] {
        let entries = WidgetData.snapshot(gateway)["windows"] as? [String: [String: Any]] ?? [:]
        return entries.keys.sorted().map { key in
            let entry = entries[key] ?? [:]
            let name = [entry["name"] as? String, entry["windowName"] as? String, String(key.prefix(4))].compactMap { $0 }.joined(separator: " · ")
            return WindowEntity(id: gateway + "/" + key, name: name)
        }
    }
    func suggestedEntities() async throws -> [WindowEntity] { configuration?.gateway.map { windows($0.id) } ?? [] }
    func entities(for identifiers: [String]) async throws -> [WindowEntity] {
        let wanted = Set(identifiers)
        return Set(identifiers.compactMap { $0.split(separator: "/").first.map(String.init) }).flatMap { windows($0) }.filter { wanted.contains($0.id) }
    }
}

enum MonitorTemplate: String, AppEnum {
    case overview, status, browser, routes, tokens, quota
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "显示内容"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .overview: "综合监控",
        .status: "网关状态",
        .browser: "浏览器连接",
        .routes: "路由",
        .tokens: "Token",
        .quota: "额度",
    ]
}
enum MonitorPeriod: String, AppEnum {
    case today, week
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "周期"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [.today: "今天", .week: "近七天"]
}
struct MonitorConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "配置 Magpie 卡片"
    @Parameter(title: "网关") var gateway: GatewayEntity?
    @Parameter(title: "显示内容", default: .overview) var template: MonitorTemplate
    @Parameter(title: "Token 周期", default: .today) var period: MonitorPeriod
    @Parameter(title: "额度窗口") var window: WindowEntity?
}
