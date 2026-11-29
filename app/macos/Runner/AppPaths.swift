import Foundation

enum AppPaths {
  static var homeDirectoryURL: URL {
    let env = ProcessInfo.processInfo.environment
    if let override = env["ANTIGRAVITY_NOTIFIER_HOME"], !override.isEmpty {
      return URL(fileURLWithPath: override, isDirectory: true)
    }
    if let home = env["HOME"], !home.isEmpty {
      return URL(fileURLWithPath: home, isDirectory: true)
    }
    return FileManager.default.homeDirectoryForCurrentUser
  }

  static var appSupportDirectoryURL: URL {
    return homeDirectoryURL
      .appendingPathComponent("Library", isDirectory: true)
      .appendingPathComponent("Application Support", isDirectory: true)
      .appendingPathComponent("AntigravityTaskNotifier", isDirectory: true)
  }

  static var logsDirectoryURL: URL {
    return homeDirectoryURL
      .appendingPathComponent("Library", isDirectory: true)
      .appendingPathComponent("Logs", isDirectory: true)
      .appendingPathComponent("AntigravityTaskNotifier", isDirectory: true)
  }

  static var runDirectoryURL: URL {
    let env = ProcessInfo.processInfo.environment
    if let runOverride = env["ANTIGRAVITY_NOTIFIER_RUN_DIR"], !runOverride.isEmpty {
      return URL(fileURLWithPath: runOverride, isDirectory: true)
    }
    // Keep socket directory short (~/.agynotify) to stay well within macOS's 104-byte sun_path limit.
    return homeDirectoryURL.appendingPathComponent(".agynotify", isDirectory: true)
  }

  static var pluginInstallDirectoryURL: URL {
    return homeDirectoryURL
      .appendingPathComponent(".gemini", isDirectory: true)
      .appendingPathComponent("config", isDirectory: true)
      .appendingPathComponent("plugins", isDirectory: true)
      .appendingPathComponent("task-notifier", isDirectory: true)
  }
}
