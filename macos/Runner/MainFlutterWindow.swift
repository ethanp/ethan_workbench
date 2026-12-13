import Cocoa
import FlutterMacOS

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

    super.awakeFromNib()
  }
}
