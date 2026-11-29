import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  var suppressAutomaticPresentation = false

  override func awakeFromNib() {
    let prefs = PreferencesStore.shared.load()
    self.suppressAutomaticPresentation = prefs.startInBackground && prefs.showMenuBarIcon
    self.isRestorable = false

    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: !self.suppressAutomaticPresentation)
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

    if self.suppressAutomaticPresentation {
      self.orderOut(nil)
      NSApp.setActivationPolicy(.accessory)
    }
  }

  override func makeKeyAndOrderFront(_ sender: Any?) {
    if suppressAutomaticPresentation {
      return
    }
    super.makeKeyAndOrderFront(sender)
  }

  override func orderFront(_ sender: Any?) {
    if suppressAutomaticPresentation {
      return
    }
    super.orderFront(sender)
  }

  override func orderFrontRegardless() {
    if suppressAutomaticPresentation {
      return
    }
    super.orderFrontRegardless()
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    let prefs = PreferencesStore.shared.load()
    if prefs.backgroundMonitoringEnabled {
      // Keep menu bar monitoring running silently when the window is closed.
      if prefs.showMenuBarIcon {
        self.suppressAutomaticPresentation = true
        NSApp.setActivationPolicy(.accessory)
      }
      self.orderOut(nil)
      DiagnosticLogger.shared.log(.info, source: "window", message: "Window hidden to menu bar; background monitoring remains active")
      return false
    }
    return true
  }
}
