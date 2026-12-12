import BackgroundTasks
import Flutter
import UIKit
import WidgetKit

final class WidgetBridge {
    static let shared = WidgetBridge()
    private var pending: String?
    private var foreground: FlutterMethodChannel?
    private let taskID = "com.magpie.mobilemonitor.widgets"

    func open(_ url: URL) {
        guard url.scheme == "magpie-monitor", url.host == "widget" else { return }
        pending = url.absoluteString
        foreground?.invokeMethod("linkAvailable", arguments: nil)
    }

    func register(_ messenger: FlutterBinaryMessenger, backgroundDone: ((Bool) -> Void)? = nil) {
        let channel = FlutterMethodChannel(name: "magpie.mobile/widgets", binaryMessenger: messenger)
        if backgroundDone == nil { foreground = channel }
        channel.setMethodCallHandler { call, reply in
            guard let prefs = WidgetData.defaults else {
                reply(FlutterError(code: "widget_storage", message: "无法访问 App Group", details: nil)); return
            }
            let args = call.arguments as? [String: Any] ?? [:]
            let id = args["id"] as? String ?? ""
            let key = "snapshot." + id
            switch call.method {
            case "catalog":
                guard let raw = call.arguments as? String, let data = raw.data(using: .utf8),
                      let next = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else {
                    reply(FlutterError(code: "invalid_catalog", message: nil, details: nil)); return
                }
                for (id, old) in WidgetData.catalog where old["version"] as? Int != next[id]?["version"] as? Int {
                    prefs.removeObject(forKey: "snapshot." + id)
                }
                prefs.set(next, forKey: "catalog"); self.reload(); reply(nil)
            case "clear":
                if let id = call.arguments as? String { prefs.removeObject(forKey: "snapshot." + id); self.reload() }
                reply(nil)
            case "readSnapshot": reply(prefs.string(forKey: key))
            case "writeSnapshot":
                guard let version = args["version"] as? Int, WidgetData.catalog[id]?["version"] as? Int == version else { reply("removed"); return }
                guard prefs.string(forKey: key) == args["previous"] as? String else { reply("conflict"); return }
                guard let raw = args["snapshot"] as? String, let data = raw.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      object["instanceId"] as? String == id, object["schemaVersion"] as? Int == 1 else {
                    reply(FlutterError(code: "invalid_snapshot", message: nil, details: nil)); return
                }
                prefs.set(raw, forKey: key); self.reload(); reply("saved")
            case "boundIds":
                WidgetCenter.shared.getCurrentConfigurations { result in
                    let infos = (try? result.get()) ?? []
                    let ids = infos.filter { $0.kind == WidgetData.kind }.compactMap { $0.widgetConfigurationIntent(of: MonitorConfiguration.self)?.gateway?.id }
                    DispatchQueue.main.async { reply(Array(Set(ids))) }
                }
            case "takeLink": let value = self.pending; self.pending = nil; reply(value)
            case "widgetPreferences":
                if let raw = call.arguments as? String {
                    prefs.set(raw, forKey: "widget_preferences")
                    self.reload()
                }
                reply(nil)
            case "backgroundFinished": reply(nil); backgroundDone?(call.arguments as? Bool == true)
            default: reply(FlutterMethodNotImplemented)
            }
        }
    }
    private func reload() { WidgetCenter.shared.reloadTimelines(ofKind: WidgetData.kind) }

    func registerTasks(app: AppDelegate) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: .main) { task in
            guard let refresh = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            self.schedule()
            let engine = FlutterEngine(name: "magpie-widget-refresh", project: nil, allowHeadlessExecution: true)
            var complete = false
            func finish(_ success: Bool) {
                guard !complete else { return }
                complete = true
                refresh.expirationHandler = nil
                refresh.setTaskCompleted(success: success)
                DispatchQueue.main.async { engine.destroyContext() }
            }
            refresh.expirationHandler = { DispatchQueue.main.async { finish(false) } }
            guard engine.run(withEntrypoint: "widgetBackground") else { finish(false); return }
            GeneratedPluginRegistrant.register(with: engine)
            app.registerSecureStorage(engine.binaryMessenger)
            self.register(engine.binaryMessenger, backgroundDone: finish)
        }
    }
    func schedule() {
        guard !WidgetData.catalog.isEmpty else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
