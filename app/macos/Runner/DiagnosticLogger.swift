import Foundation

enum LogLevel: String {
  case info
  case warn
  case error
}

final class DiagnosticLogger {
  static let shared = DiagnosticLogger()

  private let queue = DispatchQueue(label: "com.antigravity.notifier.logger", qos: .utility)
  private let maxFileBytes: UInt64 = 2 * 1024 * 1024
  private let isoFormatter: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
  }()

  let logDirectoryURL: URL
  let logFileURL: URL

  private init() {
    self.logDirectoryURL = AppPaths.logsDirectoryURL
    self.logFileURL = logDirectoryURL.appendingPathComponent("notifier.log")
    ensureDirectory()
  }

  private func ensureDirectory() {
    try? FileManager.default.createDirectory(
      at: logDirectoryURL,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
  }

  func log(_ level: LogLevel, source: String = "app", message: String, data: [String: Any]? = nil) {
    let timestamp = isoFormatter.string(from: Date())
    var payload: [String: Any] = [
      "ts": timestamp,
      "source": source,
      "level": level.rawValue,
      "message": message,
    ]
    if let data = data, !data.isEmpty {
      payload["data"] = data
    }

    queue.async { [weak self] in
      guard let self = self else { return }
      self.ensureDirectory()
      self.rotateIfNeeded()
      guard let jsonData = try? JSONSerialization.data(withJSONObject: payload, options: []),
            var line = String(data: jsonData, encoding: .utf8) else {
        return
      }
      line.append("\n")
      guard let lineData = line.data(using: .utf8) else { return }

      if FileManager.default.fileExists(atPath: self.logFileURL.path) {
        if let handle = try? FileHandle(forWritingTo: self.logFileURL) {
          defer { try? handle.close() }
          _ = try? handle.seekToEnd()
          try? handle.write(contentsOf: lineData)
        }
      } else {
        FileManager.default.createFile(
          atPath: self.logFileURL.path,
          contents: lineData,
          attributes: [.posixPermissions: 0o600]
        )
      }
    }
  }

  private func rotateIfNeeded() {
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: logFileURL.path),
          let size = attrs[.size] as? UInt64,
          size >= maxFileBytes else {
      return
    }
    let rotatedURL = logDirectoryURL.appendingPathComponent("notifier.log.1")
    try? FileManager.default.removeItem(at: rotatedURL)
    try? FileManager.default.moveItem(at: logFileURL, to: rotatedURL)
  }

  func readRecentEntries(limit: Int = 50) -> [[String: Any]] {
    return queue.sync {
      var results: [[String: Any]] = []
      for url in [logFileURL, logDirectoryURL.appendingPathComponent("plugin-bridge.log")] {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
        let lines = content.split(separator: "\n").suffix(limit)
        for line in lines {
          guard let data = line.data(using: .utf8),
                let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            continue
          }
          results.append(obj)
        }
      }
      results.sort { a, b in
        let tsA = a["ts"] as? String ?? ""
        let tsB = b["ts"] as? String ?? ""
        return tsA > tsB
      }
      return Array(results.prefix(limit))
    }
  }
}
