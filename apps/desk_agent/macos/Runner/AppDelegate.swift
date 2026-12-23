import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  /// Tells Dart that the owner asked for the app (A17): `activated` when the
  /// app became active, or was reopened, with its window not on screen.
  private var appChannel: FlutterMethodChannel?

  /// The launch's own activation is not a request: a start at login (A8) is
  /// active with its window hidden on purpose. Requests count from the first
  /// time the app has been inactive.
  private var resignedOnce = false

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    // desk-agent lives in the menu bar (A4): closing the window leaves the tray
    // icon running, like a native menu-bar app. Quit is the tray's "Zakończ".
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    if let controller = mainFlutterWindow?.contentViewController as? FlutterViewController {
      appChannel = FlutterMethodChannel(
        name: "desk_agent/app", binaryMessenger: controller.engine.binaryMessenger)
    }
    let center = NotificationCenter.default
    center.addObserver(
      forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.resignedOnce = true }
    center.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in
      guard let self = self, self.resignedOnce else { return }
      self.askForWindow()
    }
    super.applicationDidFinishLaunching(notification)
  }

  // The Dock icon, `open`, or a launcher reopening the running app.
  override func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows flag: Bool
  ) -> Bool {
    askForWindow()
    return true
  }

  /// Ask Dart for the full window, unless it is already on screen (a click on
  /// the menu-bar icon shows the window before it activates the app).
  private func askForWindow() {
    if mainFlutterWindow?.isVisible == true { return }
    appChannel?.invokeMethod("activated", arguments: nil)
  }
}
