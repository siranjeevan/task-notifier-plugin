import Foundation
import ServiceManagement

final class LaunchAtLoginManager {
  static let shared = LaunchAtLoginManager()

  private init() {}

  func status() -> [String: Any] {
    if #available(macOS 13.0, *) {
      let serviceStatus = SMAppService.mainApp.status
      let enabled = serviceStatus == .enabled
      let requiresApproval = serviceStatus == .requiresApproval
      let description: String
      switch serviceStatus {
      case .enabled:
        description = "enabled"
      case .requiresApproval:
        description = "requires_approval"
      case .notRegistered:
        description = "disabled"
      case .notFound:
        description = "not_found"
      @unknown default:
        description = "unknown"
      }
      return [
        "supported": true,
        "enabled": enabled,
        "requiresApproval": requiresApproval,
        "status": description,
      ]
    }
    return [
      "supported": false,
      "enabled": false,
      "requiresApproval": false,
      "status": "unsupported_macos_version",
    ]
  }

  func setEnabled(_ enabled: Bool) -> [String: Any] {
    if #available(macOS 13.0, *) {
      do {
        if enabled {
          try SMAppService.mainApp.register()
        } else {
          try SMAppService.mainApp.unregister()
        }
        DiagnosticLogger.shared.log(.info, source: "launch-at-login", message: "Updated launch at login", data: ["enabled": enabled])
        var result = status()
        result["ok"] = true
        return result
      } catch {
        DiagnosticLogger.shared.log(.warn, source: "launch-at-login", message: "SMAppService update failed", data: ["error": error.localizedDescription])
        var result = status()
        result["ok"] = false
        result["error"] = error.localizedDescription
        return result
      }
    }
    var result = status()
    result["ok"] = false
    result["error"] = "Launch at login requires macOS 13.0 or newer."
    return result
  }
}
