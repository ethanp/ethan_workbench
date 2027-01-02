import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Set before launch ends, so that a notification that launched the app is told.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    PictureClipboard.register(with: engineBridge.applicationRegistrar.messenger())
    BundleVersion.register(with: engineBridge.applicationRegistrar.messenger())
    phoneAlerts.register(with: engineBridge.applicationRegistrar.messenger())
  }

  private let phoneAlerts = PhoneAlerts()

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    phoneAlerts.answerRegistration(deviceToken.map { String(format: "%02x", $0) }.joined())
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    NSLog("No push token: %@", error.localizedDescription)
    phoneAlerts.answerRegistration(nil)
  }

  /// A background push naming the notifications whose alerts have cleared.
  override func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    guard let cleared = userInfo["withdraw"] as? [String] else {
      completionHandler(.noData)
      return
    }
    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: cleared)
    completionHandler(.newData)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if let cause = response.notification.request.content.userInfo["cause"] as? String {
      phoneAlerts.open(cause)
    }
    completionHandler()
  }
}

/// Answers `PhoneNotifications`.
private final class PhoneAlerts {
  private var channel: FlutterMethodChannel?
  private var awaitingToken: [FlutterResult] = []
  private var openedCause: String?

  func register(with messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "workbench/phone_alerts", binaryMessenger: messenger)
    channel?.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "register":
        self?.requestToken(result)
      case "takeOpenedCause":
        result(self?.openedCause)
        self?.openedCause = nil
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func open(_ cause: String) {
    openedCause = cause
    channel?.invokeMethod("alertOpened", arguments: nil)
  }

  func answerRegistration(_ token: String?) {
    awaitingToken.forEach { $0(token) }
    awaitingToken = []
  }

  private func requestToken(_ result: @escaping FlutterResult) {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) {
      isAllowed, _ in
      DispatchQueue.main.async {
        guard isAllowed else {
          result(nil)
          return
        }
        self.awaitingToken.append(result)
        UIApplication.shared.registerForRemoteNotifications()
      }
    }
  }
}

/// Answers `DevicePictureClipboard`.
private enum PictureClipboard {
  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "workbench/picture_clipboard", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "pictureCopy":
          result(holdsPicture ? UIPasteboard.general.changeCount : nil)
        case "readPicture":
          // Reading is what makes iOS ask; nil when the user says no.
          let png = holdsPicture ? UIPasteboard.general.image?.pngData() : nil
          result(png.map(FlutterStandardTypedData.init(bytes:)))
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  /// Asked without reading what was copied. Text that also draws itself pastes
  /// as text; a browser's copied picture carries only its address.
  private static var holdsPicture: Bool {
    let pasteboard = UIPasteboard.general
    return pasteboard.hasImages && (!pasteboard.hasStrings || pasteboard.hasURLs)
  }
}

/// Answers `BundleVersion`.
private enum BundleVersion {
  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "workbench/bundle_version", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "buildNumber":
          result(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }
}
