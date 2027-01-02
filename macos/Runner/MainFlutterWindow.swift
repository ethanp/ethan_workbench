import Cocoa
import FlutterMacOS
import UniformTypeIdentifiers

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    // EColors.background (0xFF1A1B2E). The window and Flutter view show this
    // until the first frame, so launch never flashes white.
    let launchBackground = NSColor(srgbRed: 26 / 255, green: 27 / 255, blue: 46 / 255, alpha: 1)
    self.appearance = NSAppearance(named: .darkAqua)
    self.backgroundColor = launchBackground
    flutterViewController.backgroundColor = launchBackground

    // Below this the project list and the deploy queue rail no longer both fit
    // their floors: HomescreenRailSelection.listMinWidth (240) plus
    // queueOnlyWidth (260), with room for the window's own edges.
    self.contentMinSize = NSSize(width: 560, height: 400)

    RegisterGeneratedPlugins(registry: flutterViewController)
    PictureClipboard.register(with: flutterViewController.engine.binaryMessenger)
    BundleVersion.register(with: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

/// Answers `DevicePictureClipboard`.
private enum PictureClipboard {
  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "workbench/picture_clipboard", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "pictureCopy":
          result(holdsPicture ? NSPasteboard.general.changeCount : nil)
        case "readPicture":
          result(png.map(FlutterStandardTypedData.init(bytes:)))
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  private static var copiedFiles: [URL] {
    NSPasteboard.general.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
  }

  private static var copiedImageFile: URL? {
    copiedFiles.first { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }
  }

  private static var holdsPicture: Bool {
    let pasteboard = NSPasteboard.general
    // A copied file also carries its icon, which is not what was copied.
    if !copiedFiles.isEmpty { return copiedImageFile != nil }
    if pasteboard.availableType(from: [.png, .tiff]) == nil { return false }
    // Text that also draws itself, such as a spreadsheet's cells, pastes as
    // text. A browser's copied picture carries only its address.
    guard let text = pasteboard.string(forType: .string) else { return true }
    return URL(string: text)?.scheme?.hasPrefix("http") == true
  }

  private static var png: Data? {
    guard holdsPicture else { return nil }
    let pasteboard = NSPasteboard.general
    let file = copiedImageFile.flatMap { try? Data(contentsOf: $0) }
    guard let picture = file ?? pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
    else { return nil }
    return NSBitmapImageRep(data: picture)?.representation(using: .png, properties: [:])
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
