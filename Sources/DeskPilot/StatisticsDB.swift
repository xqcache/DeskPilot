import Foundation
import SQLite3

// One connection per serial writer. Feature-owned tables keep recording
// lifecycles independent. No per-event history, transcripts, or audio.
final class StatisticsDB {
  static let url = URL.applicationSupportDirectory.appending(path: "DeskPilot/statistics.sqlite3")
  struct Failure: Error {}
  private(set) var handle: OpaquePointer?
  init(url: URL, readOnly: Bool = false) throws {
    if !readOnly {
      try PrivateFiles.prepare(url.deletingLastPathComponent())
      try PrivateFiles.secure(url, create: true)
      for suffix in ["-wal", "-shm", "-journal"] {
        try PrivateFiles.secure(URL(fileURLWithPath: url.path + suffix), create: false)
      }
    }
    let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
    guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK else {
      sqlite3_close(handle)
      handle = nil
      throw Failure()
    }
    sqlite3_busy_timeout(handle, 1000)
    if !readOnly {
      try exec("PRAGMA journal_mode=WAL")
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
}
