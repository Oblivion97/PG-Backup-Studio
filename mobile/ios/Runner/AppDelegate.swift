import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// The few things the Dart side cannot do itself; see `Native` in lib/core/store.dart.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "pgbs/native", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      do {
        switch call.method {
        case "filesDir":
          result(try AppDelegate.filesDir())
        case "readSecret":
          result(try AppDelegate.readSecret(args["key"] as? String ?? ""))
        case "writeSecret":
          try AppDelegate.writeSecret(args["key"] as? String ?? "", args["value"] as? String)
          result(nil)
        case "share":
          try AppDelegate.share(args["name"] as? String ?? "result.csv", args["content"] as? String ?? "")
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      } catch {
        result(FlutterError(code: "native", message: error.localizedDescription, details: nil))
      }
    }
  }

  private static func fail(_ text: String) -> NSError {
    NSError(domain: "pgbs", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
  }

  // MARK: Files

  /// Server addresses and query history stay on this phone: the folder is left out of backups.
  private static func filesDir() throws -> String {
    var dir = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try dir.setResourceValues(values)
    return dir.path
  }

  // MARK: Keychain

  private static func query(_ key: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "pgbs",
      kSecAttrAccount as String: key,
    ]
  }

  private static func readSecret(_ key: String) throws -> String? {
    var ask = query(key)
    ask[kSecReturnData as String] = true
    ask[kSecMatchLimit as String] = kSecMatchLimitOne
    var found: CFTypeRef?
    let status = SecItemCopyMatching(ask as CFDictionary, &found)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = found as? Data else {
      throw fail("The keychain could not be read (\(status)).")
    }
    return String(data: data, encoding: .utf8)
  }

  private static func writeSecret(_ key: String, _ value: String?) throws {
    let gone = SecItemDelete(query(key) as CFDictionary)
    guard gone == errSecSuccess || gone == errSecItemNotFound else {
      throw fail("The keychain could not be changed (\(gone)).")
    }
    guard let value = value else { return }
    var item = query(key)
    item[kSecValueData as String] = Data(value.utf8)
    // Never copied to another phone or to a backup.
    item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    let status = SecItemAdd(item as CFDictionary, nil)
    guard status == errSecSuccess else {
      throw fail("The keychain could not save it (\(status)).")
    }
  }

  // MARK: Share sheet

  private static func share(_ name: String, _ content: String) throws {
    let files = FileManager.default
    let dir = files.temporaryDirectory.appendingPathComponent("shared", isDirectory: true)
    // Keeps only the newest export: query results should not pile up on the phone.
    try? files.removeItem(at: dir)
    try files.createDirectory(at: dir, withIntermediateDirectories: true)
    let file = dir.appendingPathComponent(name.replacingOccurrences(of: "/", with: "_"))
    try Data(content.utf8).write(to: file, options: .atomic)

    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    guard var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController else {
      throw fail("There is no window to share from.")
    }
    while let next = top.presentedViewController { top = next }
    let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
    // An iPad shows this as a bubble that needs a place to point at.
    sheet.popoverPresentationController?.sourceView = top.view
    sheet.popoverPresentationController?.sourceRect = CGRect(
      x: top.view.bounds.midX, y: top.view.bounds.maxY - 40, width: 1, height: 1)
    top.present(sheet, animated: true)
  }
}
