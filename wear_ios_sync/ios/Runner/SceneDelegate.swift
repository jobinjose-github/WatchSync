import Flutter
import UIKit
import UserNotifications

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    print("WatchSync [iOS] SceneDelegate willConnect")
    
    // Set up the notification method channel now that we have the view controller
    guard let flutterViewController = window?.rootViewController as? FlutterViewController else {
      print("WatchSync [iOS] SceneDelegate: rootViewController nil")
      return
    }
    
    let notificationChannel = FlutterMethodChannel(
      name: "com.watchsync.notifications",
      binaryMessenger: flutterViewController.binaryMessenger
    )

    print("WatchSync [iOS] MethodChannel ready: com.watchsync.notifications")
    
    notificationChannel.setMethodCallHandler { (call: FlutterMethodCall, result: @escaping FlutterResult) in
      if call.method == "requestPermission" {
        print("WatchSync [iOS] requestPermission called from Flutter")
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
          if let error = error {
            print("WatchSync [iOS] requestPermission error: \(error)")
            result(false)
          } else {
            print("WatchSync [iOS] requestPermission granted=\(granted)")
            result(granted)
            DispatchQueue.main.async {
              UIApplication.shared.registerForRemoteNotifications()
            }
          }
        }
      } else if call.method == "getNotificationAuthStatus" {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
          let statusValue: String
          switch settings.authorizationStatus {
          case .notDetermined:
            statusValue = "notDetermined"
          case .denied:
            statusValue = "denied"
          case .authorized:
            statusValue = "authorized"
          case .provisional:
            statusValue = "provisional"
          case .ephemeral:
            statusValue = "ephemeral"
          @unknown default:
            statusValue = "unknown"
          }

          print("WatchSync [iOS] getNotificationAuthStatus=\(statusValue)")
          result(statusValue)
        }
      } else {
        print("WatchSync [iOS] unknown method call: \(call.method)")
        result(FlutterMethodNotImplemented)
      }
    }
  }

  override func sceneWillEnterForeground(_ scene: UIScene) {
    super.sceneWillEnterForeground(scene)
    print("WatchSync [iOS] SceneDelegate sceneWillEnterForeground")
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    print("WatchSync [iOS] SceneDelegate sceneDidBecomeActive")
  }

  override func sceneDidEnterBackground(_ scene: UIScene) {
    super.sceneDidEnterBackground(scene)
    print("WatchSync [iOS] SceneDelegate sceneDidEnterBackground")
  }
}
