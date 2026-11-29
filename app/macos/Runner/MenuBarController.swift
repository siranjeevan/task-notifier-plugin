import Cocoa
import Foundation

final class MenuBarController: NSObject {
  static let shared = MenuBarController()

  var onOpenDashboard: (() -> Void)?
  var onToggleMonitoring: ((Bool) -> Void)?
  var onSendTestNotification: (() -> Void)?
  var onQuit: (() -> Void)?

  private var statusItem: NSStatusItem?

  private override init() {
    super.init()
  }

  func setVisible(_ visible: Bool) {
    if visible {
      if statusItem == nil {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
      }
      refreshMenu()
    } else if let item = statusItem {
      NSStatusBar.system.removeStatusItem(item)
      statusItem = nil
    }
  }

  func refreshMenu() {
    guard let item = statusItem else { return }

    let prefs = PreferencesStore.shared.load()
    let conn = IPCServer.shared.connectionStatusDictionary()
    let connState = conn["state"] as? String ?? "idle"
    let waiting = conn["waitingForUserInput"] as? Bool ?? false
    let latest = SQLiteStore.shared.latestRecord()

    if let button = item.button {
      let symbolName: String
      if !prefs.monitoringEnabled {
        symbolName = "bell.slash"
      } else if waiting {
        symbolName = "exclamationmark.bubble.fill"
      } else {
        symbolName = "bell.badge"
      }
      if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Antigravity Task Notifier") {
        img.isTemplate = true
        button.image = img
      } else {
        button.title = prefs.monitoringEnabled ? "AGY" : "AGY (Paused)"
      }
      button.toolTip = prefs.monitoringEnabled
        ? "Antigravity Task Notifier — Active"
        : "Antigravity Task Notifier — Paused"
    }

    let menu = NSMenu()

    let statusTitle = prefs.monitoringEnabled
      ? "Status: Monitoring Active"
      : "Status: Monitoring Paused"
    let statusMenuItem = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
    statusMenuItem.isEnabled = false
    menu.addItem(statusMenuItem)

    let connLabel: String
    switch connState {
    case "connected":
      let surface = (conn["connectedSurface"] as? String ?? "ide").uppercased()
      connLabel = "Antigravity: Connected (\(surface))"
    case "ide_running_awaiting_event":
      connLabel = "Antigravity: IDE Running (Ready)"
    case "plugin_not_installed":
      connLabel = "Antigravity: Plugin Not Installed"
    case "bridge_offline":
      connLabel = "Antigravity: IPC Offline"
    default:
      connLabel = "Antigravity: Waiting for IDE"
    }
    let connItem = NSMenuItem(title: connLabel, action: nil, keyEquivalent: "")
    connItem.isEnabled = false
    menu.addItem(connItem)

    if let latest = latest {
      let previewText = "\(latest.title) — \(latest.workspaceName)"
      let truncated = previewText.count > 44 ? String(previewText.prefix(43)) + "…" : previewText
      let recentItem = NSMenuItem(title: "Recent: \(truncated)", action: #selector(handleOpenDashboard), keyEquivalent: "")
      recentItem.target = self
      menu.addItem(recentItem)
    } else {
      let emptyItem = NSMenuItem(title: "Recent: No notifications yet", action: nil, keyEquivalent: "")
      emptyItem.isEnabled = false
      menu.addItem(emptyItem)
    }

    menu.addItem(.separator())

    let openItem = NSMenuItem(title: "Open Dashboard", action: #selector(handleOpenDashboard), keyEquivalent: "o")
    openItem.target = self
    menu.addItem(openItem)

    if prefs.monitoringEnabled {
      let pauseItem = NSMenuItem(title: "Pause Monitoring", action: #selector(handlePauseMonitoring), keyEquivalent: "p")
      pauseItem.target = self
      menu.addItem(pauseItem)
    } else {
      let resumeItem = NSMenuItem(title: "Resume Monitoring", action: #selector(handleResumeMonitoring), keyEquivalent: "p")
      resumeItem.target = self
      menu.addItem(resumeItem)
    }

    let testItem = NSMenuItem(title: "Send Test Notification", action: #selector(handleSendTest), keyEquivalent: "")
    testItem.target = self
    menu.addItem(testItem)

    menu.addItem(.separator())

    let quitItem = NSMenuItem(title: "Quit Antigravity Task Notifier", action: #selector(handleQuit), keyEquivalent: "q")
    quitItem.target = self
    menu.addItem(quitItem)

    item.menu = menu
  }

  @objc private func handleOpenDashboard() {
    onOpenDashboard?()
  }

  @objc private func handlePauseMonitoring() {
    onToggleMonitoring?(false)
  }

  @objc private func handleResumeMonitoring() {
    onToggleMonitoring?(true)
  }

  @objc private func handleSendTest() {
    onSendTestNotification?()
  }

  @objc private func handleQuit() {
    onQuit?()
  }
}
