import Flutter
import Security
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    WidgetBridge.shared.registerTasks(app: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MagpieSecureStorage") else {
      return
    }
    registerSecureStorage(registrar.messenger())
    registerPlatformInfo(registrar.messenger())
    WidgetBridge.shared.register(registrar.messenger())
  }

  func registerPlatformInfo(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "magpie.mobile/platform",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      if call.method == "timeZone" {
        result(TimeZone.current.identifier)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func registerSecureStorage(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "magpie.mobile/secure-storage",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      guard let arguments = call.arguments as? [String: Any],
            let reference = arguments["reference"] as? String,
            !reference.isEmpty else {
        result(FlutterError(code: "invalid_reference", message: "网关密钥引用无效", details: nil))
        return
      }

      switch call.method {
      case "read":
        self.readSecret(reference: reference, result: result)
      case "write":
        guard let value = arguments["value"] as? String, !value.isEmpty else {
          result(FlutterError(code: "invalid_secret", message: "网关密钥不能为空", details: nil))
          return
        }
        self.writeSecret(reference: reference, value: value, result: result)
      case "delete":
        self.deleteSecret(reference: reference, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func secretQuery(reference: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "com.magpie.mobilemonitor.gateway",
      kSecAttrAccount as String: reference,
    ]
  }

  private func readSecret(reference: String, result: FlutterResult) {
    var query = secretQuery(reference: reference)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecItemNotFound {
      result(nil)
    } else if status != errSecSuccess {
      result(FlutterError(code: "secure_storage_error", message: "无法读取 iOS Keychain（\(status)）", details: nil))
    } else if let data = item as? Data, let value = String(data: data, encoding: .utf8) {
      result(value)
    } else {
      result(FlutterError(code: "secure_storage_error", message: "iOS Keychain 内容无效", details: nil))
    }
  }

  private func writeSecret(reference: String, value: String, result: FlutterResult) {
    let query = secretQuery(reference: reference)
    let attributes: [String: Any] = [
      kSecValueData as String: Data(value.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if updateStatus == errSecSuccess {
      result(nil)
      return
    }
    guard updateStatus == errSecItemNotFound else {
      result(FlutterError(code: "secure_storage_error", message: "无法更新 iOS Keychain（\(updateStatus)）", details: nil))
      return
    }
    var item = query
    attributes.forEach { item[$0.key] = $0.value }
    let addStatus = SecItemAdd(item as CFDictionary, nil)
    if addStatus == errSecSuccess {
      result(nil)
    } else {
      result(FlutterError(code: "secure_storage_error", message: "无法写入 iOS Keychain（\(addStatus)）", details: nil))
    }
  }

  private func deleteSecret(reference: String, result: FlutterResult) {
    let status = SecItemDelete(secretQuery(reference: reference) as CFDictionary)
    if status == errSecSuccess || status == errSecItemNotFound {
      result(nil)
    } else {
      result(FlutterError(code: "secure_storage_error", message: "无法删除 iOS Keychain（\(status)）", details: nil))
    }
  }
}
