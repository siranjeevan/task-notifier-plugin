import Cocoa
import FlutterMacOS
import UniformTypeIdentifiers

@main
class AppDelegate: FlutterAppDelegate, FlutterStreamHandler {
  private var methodChannel: FlutterMethodChannel?
  private var eventSink: FlutterEventSink?
  private var isTerminating = false
  private var isSystemPoweringOff = false
  private var launchedAt = Date()

  override func applicationWillFinishLaunching(_ notification: Notification) {
    launchedAt = Date()
    let prefs = PreferencesStore.shared.load()
    if prefs.startInBackground && prefs.showMenuBarIcon {
      (mainFlutterWindow as? MainFlutterWindow)?.suppressAutomaticPresentation = true
      NSApp.setActivationPolicy(.accessory)
    }
    super.applicationWillFinishLaunching(notification)
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)

    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.willPowerOffNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.isSystemPoweringOff = true
    }

    let initialPrefs = PreferencesStore.shared.load()
    if initialPrefs.startMonitoringAutomatically {
      _ = PreferencesStore.shared.setMonitoringEnabled(true)
    }

    MenuBarController.shared.onOpenDashboard = { [weak self] in
      self?.showDashboardWindow()
    }
    MenuBarController.shared.onToggleMonitoring = { [weak self] enabled in
      _ = PreferencesStore.shared.setMonitoringEnabled(enabled)
      MenuBarController.shared.refreshMenu()
      self?.pushStateUpdate()
    }
    MenuBarController.shared.onSendTestNotification = { [weak self] in
      NotificationEngine.shared.sendTestNotification(kind: "completion") { _, _ in
        self?.pushStateUpdate()
      }
    }
    MenuBarController.shared.onQuit = { [weak self] in
      self?.isTerminating = true
      NSApp.terminate(nil)
    }

    NotificationEngine.shared.onStateChanged = { [weak self] in
      MenuBarController.shared.refreshMenu()
      self?.pushStateUpdate()
    }
    NotificationEngine.shared.onOpenDashboardRequested = { [weak self] in
      self?.showDashboardWindow()
    }

    IPCServer.shared.onConnectionStateChanged = { [weak self] in
      MenuBarController.shared.refreshMenu()
      self?.pushStateUpdate()
    }

    MenuBarController.shared.setVisible(initialPrefs.showMenuBarIcon)
    IPCServer.shared.start()
    NotificationEngine.shared.refreshAuthorizationStatus()
    purgeLegacyHistoryFiles()

    if initialPrefs.startInBackground && initialPrefs.showMenuBarIcon {
      (mainFlutterWindow as? MainFlutterWindow)?.suppressAutomaticPresentation = true
      mainFlutterWindow?.orderOut(nil)
      NSApp.setActivationPolicy(.accessory)
    } else {
      showDashboardWindow()
    }

    DiagnosticLogger.shared.log(.info, source: "app", message: "Antigravity Task Notifier started")
  }

  private func purgeLegacyHistoryFiles() {
    let fm = FileManager.default
    let appSupport = AppPaths.appSupportDirectoryURL
    for file in ["history.db", "history.db-wal", "history.db-shm"] {
      let url = appSupport.appendingPathComponent(file)
      if fm.fileExists(atPath: url.path) {
        try? fm.removeItem(at: url)
      }
    }
  }

  override func applicationWillTerminate(_ notification: Notification) {
    IPCServer.shared.stop()
    DiagnosticLogger.shared.log(.info, source: "app", message: "Antigravity Task Notifier terminating")
    super.applicationWillTerminate(notification)
  }

  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if isTerminating || isSystemPoweringOff {
      return .terminateNow
    }

    let prefs = PreferencesStore.shared.load()
    if prefs.backgroundMonitoringEnabled && prefs.showMenuBarIcon {
      (mainFlutterWindow as? MainFlutterWindow)?.suppressAutomaticPresentation = true
      mainFlutterWindow?.orderOut(nil)
      NSApp.setActivationPolicy(.accessory)
      DiagnosticLogger.shared.log(
        .info,
        source: "app",
        message: "Cmd+Q intercepted; hiding window to background menu bar"
      )
      return .terminateCancel
    }

    return .terminateNow
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    let prefs = PreferencesStore.shared.load()
    return !prefs.backgroundMonitoringEnabled
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag {
      if let mainWindow = mainFlutterWindow as? MainFlutterWindow,
         mainWindow.suppressAutomaticPresentation,
         Date().timeIntervalSince(launchedAt) < 2.0 {
        return false
      }
      showDashboardWindow()
    }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return false
  }

  func configureChannels(with controller: FlutterViewController) {
    IPCServer.shared.start()
    let messenger = controller.engine.binaryMessenger
    let channel = FlutterMethodChannel(name: "com.antigravity.notifier/native", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handleMethodCall(call, result: result)
    }
    self.methodChannel = channel

    let events = FlutterEventChannel(name: "com.antigravity.notifier/events", binaryMessenger: messenger)
    events.setStreamHandler(self)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.eventSink = events
    pushStateUpdate()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    return nil
  }

  func showDashboardWindow() {
    if let window = mainFlutterWindow as? MainFlutterWindow {
      window.suppressAutomaticPresentation = false
    }
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    if let window = mainFlutterWindow {
      window.makeKeyAndOrderFront(nil)
      window.orderFrontRegardless()
    }
  }

  private func pushStateUpdate() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, let sink = self.eventSink else { return }
      sink(self.buildSnapshot())
    }
  }

  private func buildSnapshot() -> [String: Any] {
    let prefs = PreferencesStore.shared.load().toDictionary()
    let connection = IPCServer.shared.connectionStatusDictionary()
    let launchAtLogin = LaunchAtLoginManager.shared.status()

    var snapshot: [String: Any] = [
      "preferences": prefs,
      "connection": connection,
      "permissionStatus": NotificationEngine.shared.permissionStatusString(),
      "launchAtLogin": launchAtLogin,
    ]
    if let err = NotificationEngine.shared.lastPermissionError {
      snapshot["permissionError"] = err
    }
    return snapshot
  }

  private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getSnapshot":
      IPCServer.shared.refreshEnvironmentStatus()
      NotificationEngine.shared.refreshAuthorizationStatus { _ in
        result(self.buildSnapshot())
      }

    case "updatePreferences":
      guard let args = call.arguments as? [String: Any] else {
        result(FlutterError(code: "INVALID_ARGS", message: "Expected map of preferences", details: nil))
        return
      }
      let updated = PreferencesStore.shared.update(from: args)
      MenuBarController.shared.setVisible(updated.showMenuBarIcon)
      MenuBarController.shared.refreshMenu()
      pushStateUpdate()
      result(updated.toDictionary())

    case "setMonitoringEnabled":
      let args = call.arguments as? [String: Any]
      let enabled = args?["enabled"] as? Bool ?? true
      let updated = PreferencesStore.shared.setMonitoringEnabled(enabled)
      MenuBarController.shared.refreshMenu()
      pushStateUpdate()
      result(updated.toDictionary())

    case "requestNotificationPermission":
      NotificationEngine.shared.requestAuthorization { granted, error in
        result([
          "granted": granted,
          "status": NotificationEngine.shared.permissionStatusString(),
          "error": error as Any,
        ])
      }

    case "openNotificationSettings":
      NotificationEngine.shared.openSystemNotificationSettings()
      result(true)

    case "setLaunchAtLogin":
      let args = call.arguments as? [String: Any]
      let enabled = args?["enabled"] as? Bool ?? false
      let res = LaunchAtLoginManager.shared.setEnabled(enabled)
      pushStateUpdate()
      result(res)

    case "sendTestNotification":
      let args = call.arguments as? [String: Any]
      let kind = args?["kind"] as? String ?? "completion"
      NotificationEngine.shared.sendTestNotification(kind: kind) { accepted, error in
        result([
          "accepted": accepted,
          "error": error as Any,
        ])
      }

    case "previewSound":
      let args = call.arguments as? [String: Any]
      let soundName = args?["soundName"] as? String ?? "Glass"
      NotificationEngine.shared.previewSound(named: soundName)
      result(true)

    case "pickCustomSound":
      let panel = NSOpenPanel()
      var allowed: [UTType] = [.aiff, .wav]
      if let caf = UTType(filenameExtension: "caf") {
        allowed.append(caf)
      }
      panel.allowedContentTypes = allowed
      panel.canChooseFiles = true
      panel.canChooseDirectories = false
      panel.allowsMultipleSelection = false
      panel.title = "Choose Notification Sound (.aiff, .wav, .caf)"
      panel.begin { response in
        guard response == .OK, let srcURL = panel.url else {
          result(["picked": false])
          return
        }
        let soundsDir = AppPaths.homeDirectoryURL
          .appendingPathComponent("Library", isDirectory: true)
          .appendingPathComponent("Sounds", isDirectory: true)
        do {
          try FileManager.default.createDirectory(at: soundsDir, withIntermediateDirectories: true)
          let destURL = soundsDir.appendingPathComponent(srcURL.lastPathComponent)
          if FileManager.default.fileExists(atPath: destURL.path) {
            try FileManager.default.removeItem(at: destURL)
          }
          try FileManager.default.copyItem(at: srcURL, to: destURL)
          NotificationEngine.shared.previewSound(named: srcURL.lastPathComponent)
          result(["picked": true, "soundName": srcURL.lastPathComponent])
        } catch {
          result(FlutterError(code: "SOUND_IMPORT_FAILED", message: error.localizedDescription, details: nil))
        }
      }

    case "getDiagnosticLogs":
      let args = call.arguments as? [String: Any]
      let limit = args?["limit"] as? Int ?? 50
      result(DiagnosticLogger.shared.readRecentEntries(limit: limit))

    case "installLocalPlugin":
      let args = call.arguments as? [String: Any]
      let requestedPath = (args?["sourcePath"] as? String) ?? "bundled"
      let resolvedPath: String
      if requestedPath == "bundled" {
        if let bundledURL = Bundle.main.resourceURL?.appendingPathComponent("antigravity-plugin"),
           FileManager.default.fileExists(atPath: bundledURL.path) {
          resolvedPath = bundledURL.path
        } else {
          result(["installed": false, "error": "Bundled antigravity-plugin not found in app Resources."])
          return
        }
      } else {
        resolvedPath = requestedPath
      }
      result(installPluginDirectory(from: resolvedPath))

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func installPluginDirectory(from sourcePath: String) -> [String: Any] {
    let fm = FileManager.default
    let srcURL = URL(fileURLWithPath: sourcePath)
    let manifestURL = srcURL.appendingPathComponent("plugin.json")
    guard fm.fileExists(atPath: manifestURL.path) else {
      return ["installed": false, "error": "plugin.json not found at \(sourcePath)"]
    }

    let targetURL = URL(fileURLWithPath: IPCServer.shared.pluginPath)
    let parentURL = targetURL.deletingLastPathComponent()
    do {
      try fm.createDirectory(at: parentURL, withIntermediateDirectories: true)
      if fm.fileExists(atPath: targetURL.path) {
        try fm.removeItem(at: targetURL)
      }
      try fm.createDirectory(at: targetURL, withIntermediateDirectories: true)
      for item in ["plugin.json", "hooks.json", "package.json", "assets", "scripts"] {
        let itemSrc = srcURL.appendingPathComponent(item)
        let itemDst = targetURL.appendingPathComponent(item)
        if fm.fileExists(atPath: itemSrc.path) {
          try fm.copyItem(at: itemSrc, to: itemDst)
        }
      }
      let runHook = targetURL.appendingPathComponent("scripts/run-hook.sh")
      if fm.fileExists(atPath: runHook.path) {
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: runHook.path)
      }
      IPCServer.shared.refreshEnvironmentStatus()
      MenuBarController.shared.refreshMenu()
      pushStateUpdate()
      DiagnosticLogger.shared.log(.info, source: "plugin-install", message: "Installed task-notifier plugin", data: ["target": targetURL.path])
      return ["installed": true, "targetPath": targetURL.path]
    } catch {
      return ["installed": false, "error": error.localizedDescription]
    }
  }
}
