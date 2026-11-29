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
    refreshAuthorizationStatus()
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

  func requestAuthorization(completion: ((Bool, String?) -> Void)? = nil) {
    center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, error in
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

    let soundName =
      (event.eventType == "agent.input_required" || event.eventType == "agent.approval_required")
      ? prefs.actionRequiredSound
      : prefs.completionSound

    deliverNativeNotification(
      identifier: event.eventId,
      title: formatted.title,
      subtitle: formatted.subtitle,
      body: formatted.body,
      soundName: soundName,
      isHistoryBacked: true
    )

    return "accepted"
  }

  func sendTestNotification(kind: String, completion: @escaping (Bool, String?) -> Void) {
    let prefs = PreferencesStore.shared.load()
    let isAction = kind == "action_required"
    let title = isAction ? "Antigravity — Action Required (Test)" : "Antigravity — Task Completed (Test)"
    let subtitle = "Antigravity Task Notifier"
    let body = isAction
      ? "Test alert: This is how input-required notifications appear."
      : "Test alert: Your agent has finished the current task at \(timeFormatter.string(from: Date()))."
    let soundName = isAction ? prefs.actionRequiredSound : prefs.completionSound

    deliverNativeNotification(
      identifier: "manual-test-\(UUID().uuidString)",
      title: title,
      subtitle: subtitle,
      body: body,
      soundName: soundName,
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
        content.threadIdentifier = "com.antigravity.notifier"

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
        self.center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
          DispatchQueue.main.async {
            self.refreshAuthorizationStatus()
          }
          if granted {
            dispatchBlock()
          } else {
            let msg = error?.localizedDescription ?? "macOS notification permission was not granted."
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

  private func resolveSound(named soundName: String) -> UNNotificationSound? {
    let trimmed = soundName.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty || trimmed.caseInsensitiveCompare("None") == .orderedSame {
      return nil
    }
    if trimmed.caseInsensitiveCompare("Default") == .orderedSame {
      return .default
    }
    return UNNotificationSound(named: UNNotificationSoundName("\(trimmed).aiff"))
  }

  private func formatNotification(
    event: IncomingNotifierEvent,
    prefs: NotifierPreferences
  ) -> (title: String, subtitle: String, body: String) {
    let localTime = timeFormatter.string(from: event.timestampDate)
    let durationLabel = formatDuration(event.durationMs)
    let subtitle = durationLabel != nil ? "\(event.workspaceName) • \(durationLabel!)" : event.workspaceName
    let preview = prefs.notificationPreviewEnabled ? event.taskPreview : nil

    switch event.eventType {
    case "task.completed":
      let title = "Antigravity — Task Completed"
      let body: String
      if let preview = preview, !preview.isEmpty {
        body = "Finished \"\(preview)\" at \(localTime)."
      } else {
        body = "Your agent has finished the current task at \(localTime)."
      }
      return (title, subtitle, body)

    case "task.failed":
      let title = "Antigravity — Task Stopped"
      let reason = event.terminationReason ?? event.subtype
      let body = "Agent stopped (\(reason)) at \(localTime)."
      return (title, subtitle, body)

    case "agent.input_required":
      let title = "Antigravity — Action Required"
      let body: String
      if let preview = preview, !preview.isEmpty {
        body = "Agent needs your input: \"\(preview)\""
      } else {
        body = "Your agent is waiting for your input to continue."
      }
      return (title, event.workspaceName, body)

    case "agent.approval_required":
      let title = "Antigravity — Approval Required"
      let body: String
      if let preview = preview, !preview.isEmpty {
        body = "Agent requested permission: \"\(preview)\""
      } else {
        body = "Your agent is waiting for your approval."
      }
      return (title, event.workspaceName, body)

    default:
      return ("Antigravity Task Notifier", event.workspaceName, "Lifecycle update at \(localTime).")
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
      self?.onOpenDashboardRequested?()
    }
    completionHandler()
  }
}
