import Cocoa
import CryptoKit
import Darwin
import Foundation
import Security

final class IPCServer {
  static let shared = IPCServer()

  var onConnectionStateChanged: (() -> Void)?

  let runDirectoryURL: URL
  let socketURL: URL
  let tokenURL: URL

  private var listenFD: Int32 = -1
  private var readSource: DispatchSourceRead?
  private let serverQueue = DispatchQueue(label: "com.antigravity.notifier.ipc", qos: .userInitiated)
  private var sharedToken: String = ""
  private var seenNonces: [String: Date] = [:]
  private let nonceLock = NSLock()
  private var ideCheckTimer: Timer?

  private(set) var isListening: Bool = false
  private(set) var socketError: String?
  private(set) var antigravityIdeRunning: Bool = false
  private(set) var antigravityConnected: Bool = false
  private(set) var connectedSurface: String = "unknown"
  private(set) var lastEventTimestamp: String?
  private(set) var waitingForUserInput: Bool = false
  private(set) var pluginInstalled: Bool = false
  private(set) var pluginPath: String = ""

  private let isoWithFractional: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
  }()

  private let isoBasic: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f
  }()

  private init() {
    self.runDirectoryURL = AppPaths.runDirectoryURL
    self.socketURL = runDirectoryURL.appendingPathComponent("events.sock")
    self.tokenURL = runDirectoryURL.appendingPathComponent("ipc.token")
    self.pluginPath = AppPaths.pluginInstallDirectoryURL.path
  }

  func start() {
    serverQueue.async { [weak self] in
      guard let self = self, !self.isListening else { return }
      self.startInternal()
    }
    DispatchQueue.main.async { [weak self] in
      self?.refreshEnvironmentStatus()
      self?.ideCheckTimer?.invalidate()
      self?.ideCheckTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
        self?.refreshEnvironmentStatus()
      }
    }
  }

  func stop() {
    DispatchQueue.main.async { [weak self] in
      self?.ideCheckTimer?.invalidate()
      self?.ideCheckTimer = nil
    }
    serverQueue.sync {
      readSource?.cancel()
      readSource = nil
      if listenFD >= 0 {
        close(listenFD)
        listenFD = -1
      }
      try? FileManager.default.removeItem(at: socketURL)
      isListening = false
    }
  }

  func refreshEnvironmentStatus() {
    let runningApps = NSWorkspace.shared.runningApplications
    let ideDetected = runningApps.contains { app in
      let name = app.localizedName ?? ""
      let bundleId = app.bundleIdentifier ?? ""
      return name.localizedCaseInsensitiveContains("Antigravity")
        || bundleId.localizedCaseInsensitiveContains("antigravity")
    } || isAgyProcessRunning()

    let globalHooksURL = URL(fileURLWithPath: pluginPath).appendingPathComponent("hooks.json")
    let installed = FileManager.default.fileExists(atPath: globalHooksURL.path)

    let changed = (ideDetected != antigravityIdeRunning) || (installed != pluginInstalled)
    antigravityIdeRunning = ideDetected
    pluginInstalled = installed

    if !ideDetected && antigravityConnected {
      // IDE closed or restarted; wait for next lifecycle hook to reconfirm live connection.
      antigravityConnected = false
      waitingForUserInput = false
      DiagnosticLogger.shared.log(.info, source: "ipc", message: "Antigravity IDE process no longer running; awaiting reconnect")
      onConnectionStateChanged?()
      return
    }

    if changed {
      onConnectionStateChanged?()
    }
  }

  func connectionStatusDictionary() -> [String: Any] {
    let state: String
    if !isListening {
      state = "bridge_offline"
    } else if antigravityConnected && antigravityIdeRunning {
      state = "connected"
    } else if antigravityIdeRunning {
      state = pluginInstalled ? "ide_running_awaiting_event" : "plugin_not_installed"
    } else if antigravityConnected {
      state = "connected"
    } else {
      state = pluginInstalled ? "idle" : "plugin_not_installed"
    }

    var dict: [String: Any] = [
      "state": state,
      "ipcListening": isListening,
      "socketPath": socketURL.path,
      "ideRunning": antigravityIdeRunning,
      "connected": antigravityConnected,
      "connectedSurface": connectedSurface,
      "waitingForUserInput": waitingForUserInput,
      "pluginInstalled": pluginInstalled,
      "pluginPath": pluginPath,
    ]
    if let lastEventTimestamp = lastEventTimestamp {
      dict["lastEventTimestamp"] = lastEventTimestamp
    }
    if let socketError = socketError {
      dict["socketError"] = socketError
    }
    return dict
  }

  private func startInternal() {
    do {
      try FileManager.default.createDirectory(
        at: runDirectoryURL,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
      )
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: runDirectoryURL.path)
      sharedToken = try ensureSharedToken()
    } catch {
      socketError = "Failed to initialize IPC security directory: \(error.localizedDescription)"
      DiagnosticLogger.shared.log(.error, source: "ipc", message: socketError!)
      return
    }

    if FileManager.default.fileExists(atPath: socketURL.path) {
      try? FileManager.default.removeItem(at: socketURL)
    }

    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else {
      socketError = "socket() failed with errno \(errno)"
      DiagnosticLogger.shared.log(.error, source: "ipc", message: socketError!)
      return
    }

    let flags = fcntl(fd, F_GETFL, 0)
    if flags >= 0 {
      _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
    }

    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let pathBytes = Array(socketURL.path.utf8)
    let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
    guard pathBytes.count < maxLen else {
      close(fd)
      socketError = "Unix socket path exceeds sun_path limit."
      DiagnosticLogger.shared.log(.error, source: "ipc", message: socketError!)
      return
    }

    withUnsafeMutablePointer(to: &addr.sun_path.0) { ptr in
      ptr.initialize(repeating: 0, count: maxLen)
      for (idx, byte) in pathBytes.enumerated() {
        ptr.advanced(by: idx).pointee = Int8(bitPattern: byte)
      }
    }

    let bindResult = withUnsafePointer(to: &addr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
        bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }

    guard bindResult == 0 else {
      let err = errno
      close(fd)
      socketError = "bind() failed with errno \(err)"
      DiagnosticLogger.shared.log(.error, source: "ipc", message: socketError!)
      return
    }

    chmod(socketURL.path, mode_t(0o600))

    guard listen(fd, 32) == 0 else {
      let err = errno
      close(fd)
      socketError = "listen() failed with errno \(err)"
      DiagnosticLogger.shared.log(.error, source: "ipc", message: socketError!)
      return
    }

    listenFD = fd
    isListening = true
    socketError = nil

    let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: serverQueue)
    source.setEventHandler { [weak self] in
      self?.acceptPendingConnections()
    }
    source.setCancelHandler { [weak self] in
      if let fd = self?.listenFD, fd >= 0 {
        close(fd)
        self?.listenFD = -1
      }
    }
    readSource = source
    source.resume()

    DiagnosticLogger.shared.log(.info, source: "ipc", message: "UNIX domain socket IPC listening", data: ["path": socketURL.path])
    DispatchQueue.main.async { [weak self] in
      self?.onConnectionStateChanged?()
    }
  }

  private func ensureSharedToken() throws -> String {
    if let existing = try? String(contentsOf: tokenURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
       existing.count == 64,
       existing.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil {
      try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tokenURL.path)
      return existing
    }

    var bytes = [UInt8](repeating: 0, count: 32)
    let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    guard status == errSecSuccess else {
      throw NSError(domain: "IPCServer", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "SecRandomCopyBytes failed"])
    }
    let token = bytes.map { String(format: "%02x", $0) }.joined()
    guard let data = token.data(using: .utf8) else {
      throw NSError(domain: "IPCServer", code: -1, userInfo: [NSLocalizedDescriptionKey: "UTF-8 conversion failed"])
    }
    FileManager.default.createFile(atPath: tokenURL.path, contents: data, attributes: [.posixPermissions: 0o600])
    return token
  }

  private func acceptPendingConnections() {
    while true {
      var clientAddr = sockaddr_un()
      var len = socklen_t(MemoryLayout<sockaddr_un>.size)
      let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
          accept(listenFD, sockPtr, &len)
        }
      }
      if clientFD < 0 {
        break
      }
      handleClient(fd: clientFD)
    }
  }

  private func handleClient(fd: Int32) {
    defer { close(fd) }

    // Clear inherited O_NONBLOCK so SO_RCVTIMEO governs blocking reads cleanly.
    let clientFlags = fcntl(fd, F_GETFL, 0)
    if clientFlags >= 0 && (clientFlags & O_NONBLOCK) != 0 {
      _ = fcntl(fd, F_SETFL, clientFlags & ~O_NONBLOCK)
    }

    var timeout = timeval(tv_sec: 2, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    let maxBytes = 16384

    while data.count <= maxBytes {
      let readCount = read(fd, &buffer, buffer.count)
      if readCount > 0 {
        data.append(contentsOf: buffer[0..<readCount])
        if data.contains(0x0A) {
          break
        }
      } else {
        break
      }
    }

    if data.count > maxBytes {
      sendAck(fd: fd, ok: false, eventId: nil, status: nil, error: "payload_too_large")
      return
    }

    guard let rawString = String(data: data, encoding: .utf8)?
      .split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true)
      .first else {
      sendAck(fd: fd, ok: false, eventId: nil, status: nil, error: "empty_payload")
      return
    }

    let lineData = Data(rawString.utf8)
    guard let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
      DiagnosticLogger.shared.log(.warn, source: "ipc", message: "Rejected invalid JSON payload")
      sendAck(fd: fd, ok: false, eventId: nil, status: nil, error: "invalid_json")
      return
    }

    switch validateAndAuthenticate(obj) {
    case .failure(let err):
      DiagnosticLogger.shared.log(.warn, source: "ipc", message: "Rejected IPC event", data: ["error": err.reason])
      sendAck(fd: fd, ok: false, eventId: obj["eventId"] as? String, status: nil, error: err.reason)

    case .success(let event):
      DispatchQueue.main.async { [weak self] in
        self?.antigravityConnected = true
        self?.connectedSurface = event.ideSurface
        self?.lastEventTimestamp = event.timestamp
        if event.eventType == "agent.input_required" || event.eventType == "agent.approval_required" {
          self?.waitingForUserInput = true
        } else if event.eventType == "agent.input_resolved" || event.eventType == "task.completed" || event.eventType == "task.failed" {
          self?.waitingForUserInput = false
        }
        self?.onConnectionStateChanged?()
      }
      let status = NotificationEngine.shared.processEvent(event)
      sendAck(fd: fd, ok: true, eventId: event.eventId, status: status, error: nil)
    }
  }

  private struct ValidationError: Error {
    let reason: String
  }

  private func validateAndAuthenticate(_ obj: [String: Any]) -> Result<IncomingNotifierEvent, ValidationError> {
    guard let schemaVersion = obj["schemaVersion"] as? String, schemaVersion == "1.0" else {
      return .failure(ValidationError(reason: "invalid_schema_version"))
    }
    guard let eventId = obj["eventId"] as? String,
          eventId.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil else {
      return .failure(ValidationError(reason: "invalid_event_id"))
    }
    let allowedTypes: Set<String> = [
      "task.completed", "task.failed", "agent.input_required",
      "agent.approval_required", "agent.input_resolved", "session.started",
    ]
    guard let eventType = obj["eventType"] as? String, allowedTypes.contains(eventType) else {
      return .failure(ValidationError(reason: "invalid_event_type"))
    }
    guard let subtype = obj["subtype"] as? String, !subtype.isEmpty, subtype.count <= 64 else {
      return .failure(ValidationError(reason: "invalid_subtype"))
    }
    let allowedHooks: Set<String> = ["Stop", "PreToolUse", "PostToolUse", "SessionStart"]
    guard let sourceHook = obj["sourceHook"] as? String, allowedHooks.contains(sourceHook) else {
      return .failure(ValidationError(reason: "invalid_source_hook"))
    }
    guard let timestamp = obj["timestamp"] as? String,
          let parsedDate = isoWithFractional.date(from: timestamp) ?? isoBasic.date(from: timestamp) else {
      return .failure(ValidationError(reason: "invalid_timestamp"))
    }
    if abs(Date().timeIntervalSince(parsedDate)) > 60.0 {
      return .failure(ValidationError(reason: "timestamp_skew_exceeded"))
    }
    guard let nonce = obj["nonce"] as? String,
          nonce.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil else {
      return .failure(ValidationError(reason: "invalid_nonce"))
    }
    guard let signatureHex = obj["signature"] as? String,
          let providedSigBytes = Data(hexString: signatureHex),
          providedSigBytes.count == 32 else {
      return .failure(ValidationError(reason: "invalid_signature_format"))
    }
    guard let metadata = obj["metadata"] as? [String: Any],
          let conversationId = metadata["conversationId"] as? String,
          !conversationId.isEmpty,
          let workspaceName = metadata["workspaceName"] as? String,
          let ideSurface = metadata["ideSurface"] as? String else {
      return .failure(ValidationError(reason: "invalid_metadata"))
    }

    let modelName = metadata["modelName"] as? String
    let taskPreview = metadata["taskPreview"] as? String
    let toolName = metadata["toolName"] as? String
    let terminationReason = metadata["terminationReason"] as? String
    let fullyIdle = metadata["fullyIdle"] as? Bool
    let durationMs = (metadata["durationMs"] as? NSNumber)?.int64Value

    let canonical = [
      schemaVersion,
      eventId,
      eventType,
      subtype,
      sourceHook,
      timestamp,
      nonce,
      conversationId,
      workspaceName,
      modelName ?? "",
      taskPreview ?? "",
      toolName ?? "",
      terminationReason ?? "",
      fullyIdle.map { $0 ? "true" : "false" } ?? "",
      durationMs.map { String($0) } ?? "",
      ideSurface,
    ].joined(separator: "\n")

    let key = SymmetricKey(data: Data(sharedToken.utf8))
    let expectedMac = HMAC<SHA256>.authenticationCode(for: Data(canonical.utf8), using: key)
    let expectedData = Data(expectedMac)
    guard constantTimeEqual(expectedData, providedSigBytes) else {
      return .failure(ValidationError(reason: "hmac_verification_failed"))
    }

    // Replay protection
    nonceLock.lock()
    defer { nonceLock.unlock() }
    let now = Date()
    seenNonces = seenNonces.filter { now.timeIntervalSince($0.value) <= 120.0 }
    if seenNonces[nonce] != nil {
      return .failure(ValidationError(reason: "nonce_replayed"))
    }
    seenNonces[nonce] = now

    return .success(
      IncomingNotifierEvent(
        schemaVersion: schemaVersion,
        eventId: eventId,
        eventType: eventType,
        subtype: subtype,
        sourceHook: sourceHook,
        timestamp: timestamp,
        timestampDate: parsedDate,
        nonce: nonce,
        signature: signatureHex,
        conversationId: conversationId,
        workspaceName: workspaceName,
        modelName: modelName,
        taskPreview: taskPreview,
        toolName: toolName,
        terminationReason: terminationReason,
        fullyIdle: fullyIdle,
        durationMs: durationMs,
        ideSurface: ideSurface
      )
    )
  }

  private func constantTimeEqual(_ a: Data, _ b: Data) -> Bool {
    guard a.count == b.count else { return false }
    var diff: UInt8 = 0
    for (x, y) in zip(a, b) {
      diff |= (x ^ y)
    }
    return diff == 0
  }

  private func sendAck(fd: Int32, ok: Bool, eventId: String?, status: String?, error: String?) {
    var payload: [String: Any] = ["ok": ok]
    if let eventId = eventId { payload["eventId"] = eventId }
    if let status = status { payload["status"] = status }
    if let error = error { payload["error"] = error }
    guard let data = try? JSONSerialization.data(withJSONObject: payload),
          var str = String(data: data, encoding: .utf8) else {
      return
    }
    str.append("\n")
    _ = str.withCString { ptr in
      write(fd, ptr, strlen(ptr))
    }
  }

  private func isAgyProcessRunning() -> Bool {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
    task.arguments = ["-x", "agy"]
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = Pipe()
    do {
      try task.run()
      task.waitUntilExit()
      return task.terminationStatus == 0
    } catch {
      return false
    }
  }
}

private extension Data {
  init?(hexString: String) {
    let chars = Array(hexString)
    guard chars.count % 2 == 0 else { return nil }
    var bytes = [UInt8]()
    bytes.reserveCapacity(chars.count / 2)
    for i in stride(from: 0, to: chars.count, by: 2) {
      guard let byte = UInt8(String(chars[i...i + 1]), radix: 16) else {
        return nil
      }
      bytes.append(byte)
    }
    self.init(bytes)
  }
}
