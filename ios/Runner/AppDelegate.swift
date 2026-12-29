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

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    PictureClipboard.register(with: engineBridge.applicationRegistrar.messenger())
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
