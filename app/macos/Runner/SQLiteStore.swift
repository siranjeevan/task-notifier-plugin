import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct NotificationRecord {
  let id: Int64
  let eventId: String
  let eventType: String
  let subtype: String
  let workspaceName: String
  let modelName: String?
  let taskPreview: String?
  let title: String
  let message: String
  let timestamp: String
  let timestampEpochMs: Int64
  let durationMs: Int64?
  let deliveryStatus: String
  let deliveryError: String?

  func toDictionary() -> [String: Any] {
    var dict: [String: Any] = [
      "id": id,
      "eventId": eventId,
      "eventType": eventType,
      "subtype": subtype,
      "workspaceName": workspaceName,
      "title": title,
      "message": message,
      "timestamp": timestamp,
      "timestampEpochMs": timestampEpochMs,
      "deliveryStatus": deliveryStatus,
    ]
    if let modelName = modelName { dict["modelName"] = modelName }
    if let taskPreview = taskPreview { dict["taskPreview"] = taskPreview }
    if let durationMs = durationMs { dict["durationMs"] = durationMs }
    if let deliveryError = deliveryError { dict["deliveryError"] = deliveryError }
    return dict
  }
}

struct NotificationStats {
  let totalCompleted: Int
  let totalActionRequired: Int
  let todayCount: Int
  let totalCount: Int

  func toDictionary() -> [String: Any] {
    return [
      "totalCompleted": totalCompleted,
      "totalActionRequired": totalActionRequired,
      "todayCount": todayCount,
      "totalCount": totalCount,
    ]
  }
}

final class SQLiteStore {
  static let shared = SQLiteStore()

  private let queue = DispatchQueue(label: "com.antigravity.notifier.sqlite", qos: .userInitiated)
  private var db: OpaquePointer?
  let databaseURL: URL

  private init() {
    let appSupport = AppPaths.appSupportDirectoryURL
    try? FileManager.default.createDirectory(
      at: appSupport,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    self.databaseURL = appSupport.appendingPathComponent("history.db")
    openAndMigrate()
  }

  deinit {
    if let db = db {
      sqlite3_close(db)
    }
  }

  private func openAndMigrate() {
    queue.sync {
      var handle: OpaquePointer?
      if sqlite3_open_v2(databaseURL.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) != SQLITE_OK {
        DiagnosticLogger.shared.log(.error, source: "sqlite", message: "Failed to open SQLite database")
        return
      }
      self.db = handle
      try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: databaseURL.path)

      let schemaSQL = """
      PRAGMA journal_mode = WAL;
      PRAGMA synchronous = NORMAL;
      CREATE TABLE IF NOT EXISTS notification_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        event_id TEXT NOT NULL UNIQUE,
        event_type TEXT NOT NULL,
        subtype TEXT NOT NULL,
        workspace_name TEXT NOT NULL,
        model_name TEXT,
        task_preview TEXT,
        title TEXT NOT NULL,
        message TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        timestamp_epoch_ms INTEGER NOT NULL,
        duration_ms INTEGER,
        delivery_status TEXT NOT NULL,
        delivery_error TEXT
      );
      CREATE INDEX IF NOT EXISTS idx_history_epoch ON notification_history(timestamp_epoch_ms DESC);
      CREATE INDEX IF NOT EXISTS idx_history_type ON notification_history(event_type);
      CREATE TABLE IF NOT EXISTS dedup_events (
        event_id TEXT PRIMARY KEY,
        seen_at_ms INTEGER NOT NULL
      );
      """
      var errMsg: UnsafeMutablePointer<CChar>?
      if sqlite3_exec(handle, schemaSQL, nil, nil, &errMsg) != SQLITE_OK {
        let msg = errMsg.map { String(cString: $0) } ?? "unknown error"
        sqlite3_free(errMsg)
        DiagnosticLogger.shared.log(.error, source: "sqlite", message: "SQLite schema migration failed", data: ["error": msg])
      }
    }
  }

  func hasSeenEvent(eventId: String) -> Bool {
    return queue.sync {
      guard let db = db else { return false }
      let sql = "SELECT 1 FROM dedup_events WHERE event_id = ? LIMIT 1;"
      var stmt: OpaquePointer?
      defer { sqlite3_finalize(stmt) }
      guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
      sqlite3_bind_text(stmt, 1, eventId, -1, SQLITE_TRANSIENT)
      return sqlite3_step(stmt) == SQLITE_ROW
    }
  }

  func markEventSeen(eventId: String) {
    queue.sync {
      guard let db = db else { return }
      let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
      let sql = "INSERT OR IGNORE INTO dedup_events (event_id, seen_at_ms) VALUES (?, ?);"
      var stmt: OpaquePointer?
      defer { sqlite3_finalize(stmt) }
      if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
        sqlite3_bind_text(stmt, 1, eventId, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(stmt, 2, nowMs)
        _ = sqlite3_step(stmt)
      }

      // Prune dedup records older than 7 days to keep DB compact.
      let cutoff = nowMs - (7 * 24 * 60 * 60 * 1000)
      var pruneStmt: OpaquePointer?
      defer { sqlite3_finalize(pruneStmt) }
      if sqlite3_prepare_v2(db, "DELETE FROM dedup_events WHERE seen_at_ms < ?;", -1, &pruneStmt, nil) == SQLITE_OK {
        sqlite3_bind_int64(pruneStmt, 1, cutoff)
        _ = sqlite3_step(pruneStmt)
      }
    }
  }

  func insertNotification(
    eventId: String,
    eventType: String,
    subtype: String,
    workspaceName: String,
    modelName: String?,
    taskPreview: String?,
    title: String,
    message: String,
    timestamp: String,
    timestampEpochMs: Int64,
    durationMs: Int64?,
    deliveryStatus: String,
    deliveryError: String?
  ) {
    queue.sync {
      guard let db = db else { return }
      let sql = """
      INSERT OR REPLACE INTO notification_history
      (event_id, event_type, subtype, workspace_name, model_name, task_preview, title, message, timestamp, timestamp_epoch_ms, duration_ms, delivery_status, delivery_error)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
      """
      var stmt: OpaquePointer?
      defer { sqlite3_finalize(stmt) }
      guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }

      sqlite3_bind_text(stmt, 1, eventId, -1, SQLITE_TRANSIENT)
      sqlite3_bind_text(stmt, 2, eventType, -1, SQLITE_TRANSIENT)
      sqlite3_bind_text(stmt, 3, subtype, -1, SQLITE_TRANSIENT)
      sqlite3_bind_text(stmt, 4, workspaceName, -1, SQLITE_TRANSIENT)
      bindOptionalText(stmt, index: 5, value: modelName)
      bindOptionalText(stmt, index: 6, value: taskPreview)
      sqlite3_bind_text(stmt, 7, title, -1, SQLITE_TRANSIENT)
      sqlite3_bind_text(stmt, 8, message, -1, SQLITE_TRANSIENT)
      sqlite3_bind_text(stmt, 9, timestamp, -1, SQLITE_TRANSIENT)
      sqlite3_bind_int64(stmt, 10, timestampEpochMs)
      if let durationMs = durationMs {
        sqlite3_bind_int64(stmt, 11, durationMs)
      } else {
        sqlite3_bind_null(stmt, 11)
      }
      sqlite3_bind_text(stmt, 12, deliveryStatus, -1, SQLITE_TRANSIENT)
      bindOptionalText(stmt, index: 13, value: deliveryError)

      if sqlite3_step(stmt) != SQLITE_DONE {
        let msg = String(cString: sqlite3_errmsg(db))
        DiagnosticLogger.shared.log(.error, source: "sqlite", message: "Insert notification failed", data: ["error": msg])
      }
    }
  }

  func updateDeliveryStatus(eventId: String, status: String, error: String?) {
    queue.sync {
      guard let db = db else { return }
      let sql = "UPDATE notification_history SET delivery_status = ?, delivery_error = ? WHERE event_id = ?;"
      var stmt: OpaquePointer?
      defer { sqlite3_finalize(stmt) }
      guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
      sqlite3_bind_text(stmt, 1, status, -1, SQLITE_TRANSIENT)
      bindOptionalText(stmt, index: 2, value: error)
      sqlite3_bind_text(stmt, 3, eventId, -1, SQLITE_TRANSIENT)
      _ = sqlite3_step(stmt)
    }
  }

  func queryHistory(filter: String = "all", search: String = "", limit: Int = 200) -> [NotificationRecord] {
    return queue.sync {
      guard let db = db else { return [] }
      var clauses: [String] = []
      var args: [String] = []

      if filter == "completed" {
        clauses.append("event_type IN ('task.completed', 'task.failed')")
      } else if filter == "action_required" {
        clauses.append("event_type IN ('agent.input_required', 'agent.approval_required')")
      }

      let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmed.isEmpty {
        clauses.append("(workspace_name LIKE ? OR title LIKE ? OR message LIKE ? OR COALESCE(task_preview, '') LIKE ?)")
        let pattern = "%\(trimmed)%"
        args.append(contentsOf: [pattern, pattern, pattern, pattern])
      }

      let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
      let sql = """
      SELECT id, event_id, event_type, subtype, workspace_name, model_name, task_preview, title, message, timestamp, timestamp_epoch_ms, duration_ms, delivery_status, delivery_error
      FROM notification_history
      \(whereClause)
      ORDER BY timestamp_epoch_ms DESC, id DESC
      LIMIT ?;
      """

      var stmt: OpaquePointer?
      defer { sqlite3_finalize(stmt) }
      guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }

      for (idx, val) in args.enumerated() {
        sqlite3_bind_text(stmt, Int32(idx + 1), val, -1, SQLITE_TRANSIENT)
      }
      sqlite3_bind_int(stmt, Int32(args.count + 1), Int32(limit))

      var items: [NotificationRecord] = []
      while sqlite3_step(stmt) == SQLITE_ROW {
        items.append(rowToRecord(stmt))
      }
      return items
    }
  }

  func getStats() -> NotificationStats {
    return queue.sync {
      guard let db = db else {
        return NotificationStats(totalCompleted: 0, totalActionRequired: 0, todayCount: 0, totalCount: 0)
      }
      let startOfDay = Calendar.current.startOfDay(for: Date())
      let startOfDayMs = Int64(startOfDay.timeIntervalSince1970 * 1000)

      let sql = """
      SELECT
        COALESCE(SUM(CASE WHEN event_type IN ('task.completed', 'task.failed') THEN 1 ELSE 0 END), 0),
        COALESCE(SUM(CASE WHEN event_type IN ('agent.input_required', 'agent.approval_required') THEN 1 ELSE 0 END), 0),
        COALESCE(SUM(CASE WHEN timestamp_epoch_ms >= ? THEN 1 ELSE 0 END), 0),
        COUNT(*)
      FROM notification_history;
      """
      var stmt: OpaquePointer?
      defer { sqlite3_finalize(stmt) }
      guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
        return NotificationStats(totalCompleted: 0, totalActionRequired: 0, todayCount: 0, totalCount: 0)
      }
      sqlite3_bind_int64(stmt, 1, startOfDayMs)
      if sqlite3_step(stmt) == SQLITE_ROW {
        return NotificationStats(
          totalCompleted: Int(sqlite3_column_int(stmt, 0)),
          totalActionRequired: Int(sqlite3_column_int(stmt, 1)),
          todayCount: Int(sqlite3_column_int(stmt, 2)),
          totalCount: Int(sqlite3_column_int(stmt, 3))
        )
      }
      return NotificationStats(totalCompleted: 0, totalActionRequired: 0, todayCount: 0, totalCount: 0)
    }
  }

  func latestRecord() -> NotificationRecord? {
    return queryHistory(filter: "all", search: "", limit: 1).first
  }

  func clearHistory() {
    queue.sync {
      guard let db = db else { return }
      sqlite3_exec(db, "DELETE FROM notification_history;", nil, nil, nil)
      DiagnosticLogger.shared.log(.info, source: "sqlite", message: "Notification history cleared by user")
    }
  }

  func exportHistoryJsonString() -> String {
    let records = queryHistory(filter: "all", search: "", limit: 5000).map { $0.toDictionary() }
    let wrapper: [String: Any] = [
      "exportedAt": ISO8601DateFormatter().string(from: Date()),
      "count": records.count,
      "records": records,
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: wrapper, options: [.prettyPrinted, .sortedKeys]),
          let json = String(data: data, encoding: .utf8) else {
      return "{\"exportedAt\":\"\",\"count\":0,\"records\":[]}"
    }
    return json
  }

  private func bindOptionalText(_ stmt: OpaquePointer?, index: Int32, value: String?) {
    if let value = value {
      sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT)
    } else {
      sqlite3_bind_null(stmt, index)
    }
  }

  private func optionalColumnText(_ stmt: OpaquePointer?, index: Int32) -> String? {
    guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
          let cStr = sqlite3_column_text(stmt, index) else {
      return nil
    }
    return String(cString: cStr)
  }

  private func rowToRecord(_ stmt: OpaquePointer?) -> NotificationRecord {
    let duration: Int64? = sqlite3_column_type(stmt, 11) == SQLITE_NULL ? nil : sqlite3_column_int64(stmt, 11)
    return NotificationRecord(
      id: sqlite3_column_int64(stmt, 0),
      eventId: String(cString: sqlite3_column_text(stmt, 1)),
      eventType: String(cString: sqlite3_column_text(stmt, 2)),
      subtype: String(cString: sqlite3_column_text(stmt, 3)),
      workspaceName: String(cString: sqlite3_column_text(stmt, 4)),
      modelName: optionalColumnText(stmt, index: 5),
      taskPreview: optionalColumnText(stmt, index: 6),
      title: String(cString: sqlite3_column_text(stmt, 7)),
      message: String(cString: sqlite3_column_text(stmt, 8)),
      timestamp: String(cString: sqlite3_column_text(stmt, 9)),
      timestampEpochMs: sqlite3_column_int64(stmt, 10),
      durationMs: duration,
      deliveryStatus: String(cString: sqlite3_column_text(stmt, 12)),
      deliveryError: optionalColumnText(stmt, index: 13)
    )
  }
}
