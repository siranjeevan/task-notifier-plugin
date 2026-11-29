import Cocoa
import Foundation
import UserNotifications

struct IncomingNotifierEvent {
  let schemaVersion: String
  let eventId: String
  let eventType: String
  let subtype: String
  let sourceHook: String
  let timestamp: String
  let timestampDate: Date
  let nonce: String
  let signature: String
  let conversationId: String
  let workspaceName: String
  let modelName: String?
  let taskPreview: String?
  let toolName: String?
  let terminationReason: String?
  let fullyIdle: Bool?
  let durationMs: Int64?
  let ideSurface: String
}

final class NotificationEngine: NSObject, UNUserNotificationCenterDelegate {
  static let shared = NotificationEngine()

  var onStateChanged: (() -> Void)?
  var onOpenDashboardRequested: (() -> Void)?

  private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
  private(set) var lastPermissionError: String?

  private let center = UNUserNotificationCenter.current()
  private let timeFormatter: DateFormatter = {
    let df = DateFormatter()
    df.dateStyle = .none
    df.timeStyle = .short
    return df
  }()

  private override init() {
    super.init()
    center.delegate = self
    registerNotificationCategories()
    refreshAuthorizationStatus()
  }

  private func registerNotificationCategories() {
    let openIde = UNNotificationAction(
      identifier: "OPEN_ANTIGRAVITY",
      title: "Open Antigravity",
      options: [.foreground]
    )
    let openDashboard = UNNotificationAction(
      identifier: "OPEN_DASHBOARD",
      title: "View History",
      options: [.foreground]
    )
    let completionCategory = UNNotificationCategory(
      identifier: "ANTIGRAVITY_COMPLETION",
      actions: [openIde, openDashboard],
      intentIdentifiers: [],
      options: []
    )
    let actionCategory = UNNotificationCategory(
      identifier: "ANTIGRAVITY_ACTION_REQUIRED",
      actions: [openIde, openDashboard],
      intentIdentifiers: [],
      options: []
    )
    center.setNotificationCategories([completionCategory, actionCategory])
  }

  func refreshAuthorizationStatus(completion: ((UNAuthorizationStatus) -> Void)? = nil) {
    center.getNotificationSettings { [weak self] settings in
      DispatchQueue.main.async {
        self?.authorizationStatus = settings.authorizationStatus
        if settings.authorizationStatus == .denied {
          self?.lastPermissionError =
            "Notifications are disabled in macOS System Settings > Notifications for Antigravity Task Notifier."
        } else {
          self?.lastPermissionError = nil
        }
        self?.onStateChanged?()
        completion?(settings.authorizationStatus)
      }
    }
  }

  func requestAuthorizationIfNeededOnLaunch() {
    if ProcessInfo.processInfo.environment["ANTIGRAVITY_NOTIFIER_SKIP_AUTH_PROMPT"] == "1" {
      refreshAuthorizationStatus()
      return
    }
    center.getNotificationSettings { [weak self] settings in
      if settings.authorizationStatus == .notDetermined {
        self?.requestAuthorization()
      } else {
        self?.refreshAuthorizationStatus()
      }
    }
  }

  func requestAuthorization(completion: ((Bool, String?) -> Void)? = nil) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      NSApp.activate(ignoringOtherApps: true)
      self.center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, error in
        DispatchQueue.main.async {
          self?.refreshAuthorizationStatus { status in
            let errMsg: String?
            if let error = error {
              errMsg = error.localizedDescription
            } else if !granted || status == .denied {
              errMsg = "Notification permission was denied in macOS."
            } else {
              errMsg = nil
            }
            self?.lastPermissionError = errMsg
            self?.onStateChanged?()
            completion?(granted, errMsg)
          }
        }
      }
    }
  }

  func openSystemNotificationSettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
      NSWorkspace.shared.open(url)
    }
  }

  func permissionStatusString() -> String {
    switch authorizationStatus {
    case .authorized:
      return "authorized"
    case .denied:
      return "denied"
    case .provisional:
      return "provisional"
    case .ephemeral:
      return "ephemeral"
    case .notDetermined:
      return "not_determined"
    @unknown default:
      return "unknown"
    }
  }

  /// Processes a validated, authenticated IPC event.
  /// Returns "accepted", "duplicate", or "suppressed".
  func processEvent(_ event: IncomingNotifierEvent) -> String {
    if event.eventType != "session.started" && SQLiteStore.shared.hasSeenEvent(eventId: event.eventId) {
      DiagnosticLogger.shared.log(
        .info,
        source: "engine",
        message: "Suppressed duplicate event",
        data: ["eventId": event.eventId, "eventType": event.eventType]
      )
      return "duplicate"
    }

    if event.eventType != "session.started" {
      SQLiteStore.shared.markEventSeen(eventId: event.eventId)
    }

    if event.eventType == "session.started" || event.eventType == "agent.input_resolved" {
      DispatchQueue.main.async { [weak self] in
        self?.onStateChanged?()
      }
      return "accepted"
    }

    let prefs = PreferencesStore.shared.load()
    let formatted = formatNotification(event: event, prefs: prefs)
    let epochMs = Int64(event.timestampDate.timeIntervalSince1970 * 1000)

    if !prefs.monitoringEnabled {
      SQLiteStore.shared.insertNotification(
        eventId: event.eventId,
        eventType: event.eventType,
        subtype: event.subtype,
        workspaceName: event.workspaceName,
        modelName: event.modelName,
        taskPreview: prefs.notificationPreviewEnabled ? event.taskPreview : nil,
        title: formatted.title,
        message: formatted.body,
        timestamp: event.timestamp,
        timestampEpochMs: epochMs,
        durationMs: event.durationMs,
        deliveryStatus: "monitoring_paused",
        deliveryError: "Background monitoring is paused."
      )
      notifyStateChangedAsync()
      return "suppressed"
    }

    let categoryEnabled: Bool
    switch event.eventType {
    case "task.completed", "task.failed":
      categoryEnabled = prefs.completionNotificationsEnabled
    case "agent.input_required":
      categoryEnabled = prefs.inputRequiredNotificationsEnabled
    case "agent.approval_required":
      categoryEnabled = prefs.approvalNotificationsEnabled
    default:
      categoryEnabled = false
    }

    if !categoryEnabled {
      SQLiteStore.shared.insertNotification(
        eventId: event.eventId,
        eventType: event.eventType,
        subtype: event.subtype,
        workspaceName: event.workspaceName,
        modelName: event.modelName,
        taskPreview: prefs.notificationPreviewEnabled ? event.taskPreview : nil,
        title: formatted.title,
        message: formatted.body,
        timestamp: event.timestamp,
        timestampEpochMs: epochMs,
        durationMs: event.durationMs,
        deliveryStatus: "suppressed",
        deliveryError: "Notification category disabled in Settings."
      )
      notifyStateChangedAsync()
      return "suppressed"
    }

    // Insert as pending first; update strictly inside UNUserNotificationCenter callback.
    SQLiteStore.shared.insertNotification(
      eventId: event.eventId,
      eventType: event.eventType,
      subtype: event.subtype,
      workspaceName: event.workspaceName,
      modelName: event.modelName,
      taskPreview: prefs.notificationPreviewEnabled ? event.taskPreview : nil,
      title: formatted.title,
      message: formatted.body,
      timestamp: event.timestamp,
      timestampEpochMs: epochMs,
      durationMs: event.durationMs,
      deliveryStatus: "pending",
      deliveryError: nil
    )

    let isActionRequired =
      event.eventType == "agent.input_required" || event.eventType == "agent.approval_required"
    let soundName = isActionRequired ? prefs.actionRequiredSound : prefs.completionSound

    deliverNativeNotification(
      identifier: event.eventId,
      title: formatted.title,
      subtitle: formatted.subtitle,
      body: formatted.body,
      soundName: soundName,
      categoryIdentifier: isActionRequired ? "ANTIGRAVITY_ACTION_REQUIRED" : "ANTIGRAVITY_COMPLETION",
      timeSensitive: isActionRequired,
      isHistoryBacked: true
    )

    return "accepted"
  }

  func sendTestNotification(kind: String, completion: @escaping (Bool, String?) -> Void) {
    let prefs = PreferencesStore.shared.load()
    let isAction = kind == "action_required"
    let title = isAction ? "Action Required" : "Task Completed"
    let subtitle = ""
    let body = isAction
      ? "Your agent is waiting for your input to continue."
      : "Agent finished cleanly at \(timeFormatter.string(from: Date()))."
    let soundName = isAction ? prefs.actionRequiredSound : prefs.completionSound

    deliverNativeNotification(
      identifier: "manual-test-\(UUID().uuidString)",
      title: title,
      subtitle: subtitle,
      body: body,
      soundName: soundName,
      categoryIdentifier: isAction ? "ANTIGRAVITY_ACTION_REQUIRED" : "ANTIGRAVITY_COMPLETION",
      timeSensitive: isAction,
      isHistoryBacked: false,
      completion: completion
    )
  }

  private func deliverNativeNotification(
    identifier: String,
    title: String,
    subtitle: String,
    body: String,
    soundName: String,
    categoryIdentifier: String,
    timeSensitive: Bool,
    isHistoryBacked: Bool,
    completion: ((Bool, String?) -> Void)? = nil
  ) {
    center.getNotificationSettings { [weak self] settings in
      guard let self = self else { return }

      if settings.authorizationStatus == .denied {
        let msg = "macOS notification permission denied. Enable notifications in System Settings > Notifications."
        DispatchQueue.main.async {
          self.authorizationStatus = .denied
          self.lastPermissionError = msg
        }
        if isHistoryBacked {
          SQLiteStore.shared.updateDeliveryStatus(eventId: identifier, status: "permission_denied", error: msg)
        }
        DiagnosticLogger.shared.log(.warn, source: "notifications", message: msg, data: ["eventId": identifier])
        self.notifyStateChangedAsync()
        completion?(false, msg)
        return
      }

      let dispatchBlock = {
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = subtitle
        content.body = body
        content.sound = self.resolveSound(named: soundName)
        content.categoryIdentifier = categoryIdentifier
        content.threadIdentifier = "com.antigravity.notifier"
        if #available(macOS 12.0, *) {
          content.interruptionLevel = timeSensitive ? .timeSensitive : .active
        }

        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        self.center.add(request) { error in
          if let error = error {
            let errText = error.localizedDescription
            if isHistoryBacked {
              SQLiteStore.shared.updateDeliveryStatus(eventId: identifier, status: "failed", error: errText)
            }
            DiagnosticLogger.shared.log(
              .error,
              source: "notifications",
              message: "UNUserNotificationCenter rejected request",
              data: ["eventId": identifier, "error": errText]
            )
            self.notifyStateChangedAsync()
            completion?(false, errText)
          } else {
            if isHistoryBacked {
              SQLiteStore.shared.updateDeliveryStatus(eventId: identifier, status: "delivered", error: nil)
            }
            DiagnosticLogger.shared.log(
              .info,
              source: "notifications",
              message: "Native macOS notification accepted",
              data: ["eventId": identifier, "sound": soundName]
            )
            self.notifyStateChangedAsync()
            completion?(true, nil)
          }
        }
      }

      if settings.authorizationStatus == .notDetermined {
        if ProcessInfo.processInfo.environment["ANTIGRAVITY_NOTIFIER_SKIP_AUTH_PROMPT"] == "1" {
          let msg = "macOS notification authorization skipped in headless test mode."
          if isHistoryBacked {
            SQLiteStore.shared.updateDeliveryStatus(eventId: identifier, status: "permission_denied", error: msg)
          }
          self.notifyStateChangedAsync()
          completion?(false, msg)
          return
        }
        self.requestAuthorization { granted, errText in
          if granted {
            dispatchBlock()
          } else {
            let msg = errText ?? "macOS notification permission was not granted."
            if isHistoryBacked {
              SQLiteStore.shared.updateDeliveryStatus(eventId: identifier, status: "permission_denied", error: msg)
            }
            DiagnosticLogger.shared.log(.warn, source: "notifications", message: msg, data: ["eventId": identifier])
            self.notifyStateChangedAsync()
            completion?(false, msg)
          }
        }
      } else {
        dispatchBlock()
      }
    }
  }

  func previewSound(named soundName: String) {
    let trimmed = soundName.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty || trimmed.caseInsensitiveCompare("None") == .orderedSame {
      return
    }
    if trimmed.caseInsensitiveCompare("Default") == .orderedSame {
      NSSound.beep()
      return
    }
    if let url = resolveSoundFileURL(named: trimmed) {
      DispatchQueue.main.async {
        NSSound(contentsOf: url, byReference: true)?.play()
      }
      return
    }
    DispatchQueue.main.async {
      if let sysSound = NSSound(named: NSSound.Name(trimmed)) {
        sysSound.play()
      } else {
        NSSound.beep()
      }
    }
  }

  private func resolveSoundFileURL(named name: String) -> URL? {
    let hasExtension = name.contains(".")
    if hasExtension {
      if let url = Bundle.main.url(forResource: name, withExtension: nil) {
        return url
      }
      let userURL = AppPaths.homeDirectoryURL
        .appendingPathComponent("Library", isDirectory: true)
        .appendingPathComponent("Sounds", isDirectory: true)
        .appendingPathComponent(name)
      if FileManager.default.fileExists(atPath: userURL.path) {
        return userURL
      }
    } else {
      for ext in ["aiff", "wav", "caf"] {
        if let url = Bundle.main.url(forResource: name, withExtension: ext) {
          return url
        }
        let userURL = AppPaths.homeDirectoryURL
          .appendingPathComponent("Library", isDirectory: true)
          .appendingPathComponent("Sounds", isDirectory: true)
          .appendingPathComponent("\(name).\(ext)")
        if FileManager.default.fileExists(atPath: userURL.path) {
          return userURL
        }
      }
    }
    return nil
  }

  private func resolveSound(named soundName: String) -> UNNotificationSound? {
    let trimmed = soundName.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty || trimmed.caseInsensitiveCompare("None") == .orderedSame {
      return nil
    }
    if trimmed.caseInsensitiveCompare("Default") == .orderedSame {
      return .default
    }
    if let url = resolveSoundFileURL(named: trimmed) {
      return UNNotificationSound(named: UNNotificationSoundName(url.lastPathComponent))
    }
    DiagnosticLogger.shared.log(
      .warn,
      source: "notifications",
      message: "Requested sound file not found; falling back to default system notification sound",
      data: ["sound": trimmed]
    )
    return .default
  }

  private func formatNotification(
    event: IncomingNotifierEvent,
    prefs: NotifierPreferences
  ) -> (title: String, subtitle: String, body: String) {
    let localTime = timeFormatter.string(from: event.timestampDate)
    let preview = prefs.notificationPreviewEnabled ? event.taskPreview : nil

    switch event.eventType {
    case "task.completed":
      let title = "Task Completed"
      let body: String
      if let preview = preview, !preview.isEmpty {
        body = "“\(preview)” • \(localTime)"
      } else {
        body = "Your agent has finished the current task at \(localTime)."
      }
      return (title, "", body)

    case "task.failed":
      let title = "Task Stopped"
      let reason = event.terminationReason ?? event.subtype
      let body = "Stopped (\(reason)) at \(localTime)."
      return (title, "", body)

    case "agent.input_required":
      let title = "Action Required"
      let body: String
      if let preview = preview, !preview.isEmpty {
        body = "“\(preview)”"
      } else {
        body = "Your agent is waiting for your input to continue."
      }
      return (title, "", body)

    case "agent.approval_required":
      let title = "Approval Required"
      let body: String
      if let preview = preview, !preview.isEmpty {
        body = "“\(preview)”"
      } else {
        body = "Your agent is waiting for your approval."
      }
      return (title, "", body)

    default:
      return ("Antigravity Task Notifier", "", "Lifecycle update at \(localTime).")
    }
  }

  private func formatDuration(_ durationMs: Int64?) -> String? {
    guard let ms = durationMs, ms >= 1000 else { return nil }
    let seconds = ms / 1000
    if seconds < 60 {
      return "\(seconds)s"
    }
    let minutes = seconds / 60
    let remSeconds = seconds % 60
    return remSeconds > 0 ? "\(minutes)m \(remSeconds)s" : "\(minutes)m"
  }

  private func notifyStateChangedAsync() {
    DispatchQueue.main.async { [weak self] in
      self?.onStateChanged?()
    }
  }

  // Always show banners/sounds even when the dashboard window is active.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .sound, .list])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      if response.actionIdentifier == "OPEN_ANTIGRAVITY" {
        let runningIde = NSWorkspace.shared.runningApplications.first { app in
          let name = app.localizedName ?? ""
          return name.localizedCaseInsensitiveContains("Antigravity IDE")
            || (name.localizedCaseInsensitiveContains("Antigravity") && !name.localizedCaseInsensitiveContains("Notifier"))
        }
        if let ide = runningIde {
          ide.activate(options: [.activateIgnoringOtherApps])
        } else {
          let ideURL = URL(fileURLWithPath: "/Applications/Antigravity IDE.app")
          if FileManager.default.fileExists(atPath: ideURL.path) {
            NSWorkspace.shared.openApplication(at: ideURL, configuration: NSWorkspace.OpenConfiguration())
          }
        }
      } else {
        self?.onOpenDashboardRequested?()
      }
    }
    completionHandler()
  }
}
