import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.minSize = NSSize(width: 700, height: 580)
    self.setContentSize(NSSize(width: 780, height: 700))
    self.title = "Antigravity Task Notifier"
    self.titlebarAppearsTransparent = true
    self.backgroundColor = NSColor(calibratedRed: 0.055, green: 0.059, blue: 0.078, alpha: 1.0)
    self.isReleasedWhenClosed = false
    self.delegate = self

    RegisterGeneratedPlugins(registry: flutterViewController)
    if let appDelegate = NSApplication.shared.delegate as? AppDelegate {
      appDelegate.configureChannels(with: flutterViewController)
    }

    super.awakeFromNib()

    let prefs = PreferencesStore.shared.load()
    if prefs.startInBackground && prefs.showMenuBarIcon {
      self.orderOut(nil)
      NSApp.setActivationPolicy(.accessory)
    }
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    let prefs = PreferencesStore.shared.load()
    if prefs.backgroundMonitoringEnabled {
      // Keep menu bar monitoring running silently when the window is closed.
      self.orderOut(nil)
      if prefs.showMenuBarIcon {
        NSApp.setActivationPolicy(.accessory)
      }
      DiagnosticLogger.shared.log(.info, source: "window", message: "Window hidden to menu bar; background monitoring remains active")
      return false
    }
    return true
  }
}
