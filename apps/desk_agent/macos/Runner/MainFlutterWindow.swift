import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // A sensible default size for a desktop window with a navigation rail.
    let defaultSize = NSSize(width: 1180, height: 760)
    if let screen = self.screen ?? NSScreen.main {
      let visible = screen.visibleFrame
      let origin = NSPoint(
        x: visible.midX - defaultSize.width / 2,
        y: visible.midY - defaultSize.height / 2)
      self.setFrame(NSRect(origin: origin, size: defaultSize), display: true)
    } else {
      self.setContentSize(defaultSize)
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
