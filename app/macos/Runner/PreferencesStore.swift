import Foundation

struct NotifierPreferences {
  var monitoringEnabled: Bool
  var startMonitoringAutomatically: Bool
  var showMenuBarIcon: Bool
  var backgroundMonitoringEnabled: Bool
  var startInBackground: Bool
  var completionNotificationsEnabled: Bool
  var completionSound: String
  var notificationPreviewEnabled: Bool
  var approvalNotificationsEnabled: Bool
  var inputRequiredNotificationsEnabled: Bool
  var actionRequiredSound: String

  func toDictionary() -> [String: Any] {
    return [
      "monitoringEnabled": monitoringEnabled,
      "startMonitoringAutomatically": startMonitoringAutomatically,
      "showMenuBarIcon": showMenuBarIcon,
      "backgroundMonitoringEnabled": backgroundMonitoringEnabled,
      "startInBackground": startInBackground,
      "completionNotificationsEnabled": completionNotificationsEnabled,
      "completionSound": completionSound,
      "notificationPreviewEnabled": notificationPreviewEnabled,
      "approvalNotificationsEnabled": approvalNotificationsEnabled,
      "inputRequiredNotificationsEnabled": inputRequiredNotificationsEnabled,
      "actionRequiredSound": actionRequiredSound,
    ]
  }
}

final class PreferencesStore {
  static let shared = PreferencesStore()

  private let defaults = UserDefaults.standard

  private enum Keys {
    static let monitoringEnabled = "notifier.monitoringEnabled"
    static let startMonitoringAutomatically = "notifier.startMonitoringAutomatically"
    static let showMenuBarIcon = "notifier.showMenuBarIcon"
    static let backgroundMonitoringEnabled = "notifier.backgroundMonitoringEnabled"
    static let startInBackground = "notifier.startInBackground"
    static let completionNotificationsEnabled = "notifier.completionNotificationsEnabled"
    static let completionSound = "notifier.completionSound"
    static let notificationPreviewEnabled = "notifier.notificationPreviewEnabled"
    static let approvalNotificationsEnabled = "notifier.approvalNotificationsEnabled"
    static let inputRequiredNotificationsEnabled = "notifier.inputRequiredNotificationsEnabled"
    static let actionRequiredSound = "notifier.actionRequiredSound"
  }

  private init() {
    defaults.register(defaults: [
      Keys.monitoringEnabled: true,
      Keys.startMonitoringAutomatically: true,
      Keys.showMenuBarIcon: false,
      Keys.backgroundMonitoringEnabled: true,
      Keys.startInBackground: true,
      Keys.completionNotificationsEnabled: true,
      Keys.completionSound: "Glass",
      Keys.notificationPreviewEnabled: true,
      Keys.approvalNotificationsEnabled: true,
      Keys.inputRequiredNotificationsEnabled: true,
      Keys.actionRequiredSound: "Hero",
    ])
  }

  func load() -> NotifierPreferences {
    return NotifierPreferences(
      monitoringEnabled: defaults.bool(forKey: Keys.monitoringEnabled),
      startMonitoringAutomatically: defaults.bool(forKey: Keys.startMonitoringAutomatically),
      showMenuBarIcon: defaults.bool(forKey: Keys.showMenuBarIcon),
      backgroundMonitoringEnabled: defaults.bool(forKey: Keys.backgroundMonitoringEnabled),
      startInBackground: defaults.bool(forKey: Keys.startInBackground),
      completionNotificationsEnabled: defaults.bool(forKey: Keys.completionNotificationsEnabled),
      completionSound: defaults.string(forKey: Keys.completionSound) ?? "Glass",
      notificationPreviewEnabled: defaults.bool(forKey: Keys.notificationPreviewEnabled),
      approvalNotificationsEnabled: defaults.bool(forKey: Keys.approvalNotificationsEnabled),
      inputRequiredNotificationsEnabled: defaults.bool(forKey: Keys.inputRequiredNotificationsEnabled),
      actionRequiredSound: defaults.string(forKey: Keys.actionRequiredSound) ?? "Hero"
    )
  }

  func update(from dict: [String: Any]) -> NotifierPreferences {
    if let v = dict["monitoringEnabled"] as? Bool { defaults.set(v, forKey: Keys.monitoringEnabled) }
    if let v = dict["startMonitoringAutomatically"] as? Bool {
      defaults.set(v, forKey: Keys.startMonitoringAutomatically)
    }
    if let v = dict["showMenuBarIcon"] as? Bool { defaults.set(v, forKey: Keys.showMenuBarIcon) }
    if let v = dict["backgroundMonitoringEnabled"] as? Bool {
      defaults.set(v, forKey: Keys.backgroundMonitoringEnabled)
    }
    if let v = dict["startInBackground"] as? Bool {
      defaults.set(v, forKey: Keys.startInBackground)
    }
    if let v = dict["completionNotificationsEnabled"] as? Bool {
      defaults.set(v, forKey: Keys.completionNotificationsEnabled)
    }
    if let v = dict["completionSound"] as? String { defaults.set(v, forKey: Keys.completionSound) }
    if let v = dict["notificationPreviewEnabled"] as? Bool {
      defaults.set(v, forKey: Keys.notificationPreviewEnabled)
    }
    if let v = dict["approvalNotificationsEnabled"] as? Bool {
      defaults.set(v, forKey: Keys.approvalNotificationsEnabled)
    }
    if let v = dict["inputRequiredNotificationsEnabled"] as? Bool {
      defaults.set(v, forKey: Keys.inputRequiredNotificationsEnabled)
    }
    if let v = dict["actionRequiredSound"] as? String {
      defaults.set(v, forKey: Keys.actionRequiredSound)
    }
    defaults.synchronize()
    return load()
  }

  func setMonitoringEnabled(_ enabled: Bool) -> NotifierPreferences {
    defaults.set(enabled, forKey: Keys.monitoringEnabled)
    defaults.synchronize()
    return load()
  }
}
