import Cocoa
import FlutterMacOS
import window_manager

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

  // Started at login (A8, DESK_AGENT_AT_LOGIN=1 from the LaunchAgent): keep the
  // window hidden from the first frame, so only the menu-bar icon appears.
  override public func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
    super.order(place, relativeTo: otherWin)
    if ProcessInfo.processInfo.environment["DESK_AGENT_AT_LOGIN"] == "1" {
      hiddenWindowAtLaunch()
    }
    if place == .out { leftScreen() }
  }

  override func close() {
    super.close()
    leftScreen()
  }

  // The window went away (closed, or hidden by the menu bar) while desk-agent
  // was the active app (A17): hide the app, as a menu-bar app does, so the
  // previous app gets the focus back and the next activation (a launcher,
  // Cmd-Tab, the Dock) is one AppDelegate sees and answers with the window.
  // Checked a turn later, so a swap between the popover and the full window
  // is not taken for leaving.
  private func leftScreen() {
    DispatchQueue.main.async {
      if !self.isVisible && NSApp.isActive { NSApp.hide(nil) }
    }
  }
}
