import Foundation
import SQLite3

// One connection per serial writer. Separate tables keep the two recording
// lifecycles independent. No per-event history, transcripts, or audio.
final class StatisticsDB {
  static let url = URL.applicationSupportDirectory.appending(path: "DeskPilot/statistics.sqlite3")
  struct Failure: Error {}
  private(set) var handle: OpaquePointer?
  init(url: URL, readOnly: Bool = false) throws {
    if !readOnly {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }
    let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
    guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK else { throw Failure() }
    sqlite3_busy_timeout(handle, 1000)
    if !readOnly {
      try exec(
        """
        PRAGMA journal_mode=WAL;
        CREATE TABLE IF NOT EXISTS energy_hours (
          hour INTEGER PRIMARY KEY, seconds REAL NOT NULL, kwh REAL NOT NULL, cost REAL NOT NULL,
          priced_seconds REAL NOT NULL, peak REAL NOT NULL);
        CREATE TABLE IF NOT EXISTS remote_daily (
          day INTEGER NOT NULL, metric TEXT NOT NULL, total INTEGER NOT NULL,
          PRIMARY KEY(day,metric)) WITHOUT ROWID;
        """)
    }
  }
  deinit { sqlite3_close(handle) }
  func exec(_ sql: String) throws {
    guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw Failure() }
  }
  func statement(_ sql: String) throws -> OpaquePointer {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
      throw Failure()
    }
    return stmt
  }
  func loadRemote() throws -> [Int: RemoteTotals] {
    var results = [Int: RemoteTotals]()
    let query = try statement("SELECT day,metric,total FROM remote_daily")
    defer { sqlite3_finalize(query) }
    while true {
      let code = sqlite3_step(query)
      if code == SQLITE_DONE { return results }
      guard code == SQLITE_ROW, let name = sqlite3_column_text(query, 1) else { throw Failure() }
      let day = Int(sqlite3_column_int64(query, 0))
      let count = sqlite3_column_int64(query, 2)
      let key = String(cString: name)
      switch key {
      case "voice.samples": results[day, default: RemoteTotals()].samples = count
      case "voice.sessions": results[day, default: RemoteTotals()].sessions = Int(count)
      default:
        if key.hasPrefix("button.") {
          results[day, default: RemoteTotals()].presses[String(key.dropFirst(7))] = Int(count)
        }
      }
    }
  }
  // Daily counters are monotonic. Replaying a migration after interruption
  // cannot double-count or replace a newer counter with a stale snapshot.
  func storeRemote(_ days: [Int: RemoteTotals]) throws {
    guard !days.isEmpty else { return }
    let sql = try statement(
      """
      INSERT INTO remote_daily(day,metric,total) VALUES(?,?,?)
      ON CONFLICT(day,metric) DO UPDATE SET total=max(total,excluded.total)
      """)
    defer { sqlite3_finalize(sql) }
    try exec("BEGIN IMMEDIATE")
    do {
      for (day, value) in days {
        func write(_ name: String, _ total: Int64) throws {
          sqlite3_reset(sql)
          sqlite3_bind_int64(sql, 1, Int64(day))
          sqlite3_bind_int64(sql, 3, total)
          let result = name.withCString { key -> Int32 in
            guard
              sqlite3_bind_text(
                sql, 2, key, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK
            else { return SQLITE_ERROR }
            return sqlite3_step(sql)
          }
          guard result == SQLITE_DONE else { throw Failure() }
        }
        try write("voice.samples", value.samples)
        try write("voice.sessions", Int64(value.sessions))
        for (key, count) in value.presses { try write("button." + key, Int64(count)) }
      }
      try exec("COMMIT")
    } catch {
      try? exec("ROLLBACK")
      throw error
    }
  }
}
