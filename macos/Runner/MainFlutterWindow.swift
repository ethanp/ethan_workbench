import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    // Below this the project list and the deploy queue rail no longer both fit
    // their floors: HomescreenRailSelection.listMinWidth (240) plus
    // queueOnlyWidth (260), with room for the window's own edges.
    self.contentMinSize = NSSize(width: 560, height: 400)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
