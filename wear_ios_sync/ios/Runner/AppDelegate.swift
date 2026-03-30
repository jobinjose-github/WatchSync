import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    print("WatchSync [iOS] didFinishLaunching")
    // Set this app delegate as the notification center delegate
    // Method channel will be set up in SceneDelegate when view controller is ready
    UNUserNotificationCenter.current().delegate = self
    
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
  
  // MARK: - UNUserNotificationCenterDelegate
  
  /// Called when a notification arrives while the app is in the foreground.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let userInfo = notification.request.content.userInfo
    let content = notification.request.content
    
    print("WatchSync [iOS] willPresent title=\(content.title) bodyLen=\(content.body.count)")

    // Send notification to Flutter
    let bundleId = userInfo["bundleIdentifier"] as? String
    sendNotificationToFlutter(
      title: content.title,
      subtitle: content.subtitle,
      body: content.body,
      bundleId: bundleId,
      appName: resolveAppDisplayName(bundleId: bundleId)
    )
    
    // Show the notification even when in foreground
    var options: UNNotificationPresentationOptions = [.sound, .badge]
    if #available(iOS 14.0, *) {
      options.insert(.banner)
    } else {
      options.insert(.alert)
    }
    completionHandler(options)
  }
  
  /// Called when user taps on a notification.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let userInfo = response.notification.request.content.userInfo
    let content = response.notification.request.content
    
    print("WatchSync [iOS] didReceive title=\(content.title) bodyLen=\(content.body.count)")

    // Send notification to Flutter
    let bundleId = userInfo["bundleIdentifier"] as? String
    sendNotificationToFlutter(
      title: content.title,
      subtitle: content.subtitle,
      body: content.body,
      bundleId: bundleId,
      appName: resolveAppDisplayName(bundleId: bundleId)
    )
    
    completionHandler()
  }
  
  private func sendNotificationToFlutter(
    title: String,
    subtitle: String?,
    body: String,
    bundleId: String?,
    appName: String
  ) {
    guard let rootViewController = window?.rootViewController as? FlutterViewController else {
      print("WatchSync [iOS] sendNotificationToFlutter skipped: rootViewController nil")
      return
    }
    
    let channel = FlutterMethodChannel(
      name: "com.watchsync.notifications",
      binaryMessenger: rootViewController.binaryMessenger
    )
    
    let notificationData: [String: Any?] = [
      "title": title,
      "subtitle": subtitle,
      "body": body,
      "bundleId": bundleId,
      "appName": appName,
      "timestamp": ISO8601DateFormatter().string(from: Date())
    ]

    print("WatchSync [iOS] invokeMethod onNotificationReceived title=\(title)")
    
    channel.invokeMethod("onNotificationReceived", arguments: notificationData)
  }

  private func resolveAppDisplayName(bundleId: String?) -> String {
    guard let rawBundleId = bundleId?.trimmingCharacters(in: .whitespacesAndNewlines),
          !rawBundleId.isEmpty else {
      return ""
    }

    let key = rawBundleId.lowercased()
    let curatedNames: [String: String] = [
      "com.apple.mobilesms": "Messages",
      "in.ipstox.app": "Upstox"
    ]

    if let known = curatedNames[key] {
      return known
    }

    if key == (Bundle.main.bundleIdentifier ?? "").lowercased() {
      if let localized = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
         !localized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return localized
      }
      if let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String,
         !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return name
      }
    }

    let parts = rawBundleId.split(separator: ".").map(String.init).filter { !$0.isEmpty }
    guard !parts.isEmpty else {
      return ""
    }

    var candidate = parts.last ?? ""
    if candidate.lowercased() == "app", parts.count >= 2 {
      candidate = parts[parts.count - 2]
    }

    guard !candidate.isEmpty else {
      return ""
    }

    return candidate.prefix(1).uppercased() + candidate.dropFirst()
  }
}
