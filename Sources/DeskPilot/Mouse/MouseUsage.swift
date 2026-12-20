import Foundation
import SQLite3

struct MouseTotals: Codable, Equatable {
  var buttons = [Int: Int](), apps = [String: Int]()
  var scroll = 0, zoom = 0, gestures = 0
  var count: Int { buttons.values.reduce(0, +) }
  mutating func add(_ value: Self) {
    buttons.merge(value.buttons, uniquingKeysWith: +)
    apps.merge(value.apps, uniquingKeysWith: +)
    scroll += value.scroll
    zoom += value.zoom
    gestures += value.gestures
  }
}
final class MouseUsage {
  private let queue = DispatchQueue(label: "DeskPilot.mouse.usage", qos: .utility)
  private var db: StatisticsDB?
  private var days = [Int: [String: MouseTotals]]()
  private var pending = Set<Int>()
  private var timer: Timer?
  private(set) var error = false
  func load(_ url: URL = StatisticsDB.url) {
    guard db == nil else { return }
    do {
      let conn = try StatisticsDB(url: url)
      try conn.exec(
        "CREATE TABLE IF NOT EXISTS mouse_daily(day INTEGER PRIMARY KEY, totals TEXT NOT NULL)")
      let query = try conn.statement("SELECT day,totals FROM mouse_daily")
      defer { sqlite3_finalize(query) }
      var rows = [Int: [String: MouseTotals]]()
      while true {
        let code = sqlite3_step(query)
        if code == SQLITE_DONE { break }
        guard code == SQLITE_ROW, let raw = sqlite3_column_text(query, 1) else {
          throw StatisticsDB.Failure()
        }
        rows[Int(sqlite3_column_int(query, 0))] = try JSONDecoder().decode(
          [String: MouseTotals].self, from: Data(String(cString: raw).utf8))
      }
      days = rows
      db = conn
      error = false
    } catch { self.error = true }
  }
  func add(
    _ s: MouseScope, key: Int? = nil, steps: Int = 0, zoom: Int = 0, gesture: Int = 0,
    at: Date = Date()
  ) {
    guard db != nil else { return }
    let day = UsagePeriod.dayID(at)
    var value = MouseTotals(scroll: steps, zoom: zoom, gestures: gesture)
    if let key {
      value.buttons[key] = 1
      value.apps[s.app] = 1
    }
    days[day, default: [:]][s.model, default: MouseTotals()].add(value)
    pending.insert(day)
    if timer == nil {
      timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
        self?.save()
      }
    }
  }
  private func save() {
    timer?.invalidate()
    timer = nil
    guard let db else { return }
    let snapshot = days.filter { pending.contains($0.key) }
    pending.removeAll()
    queue.async { [weak self] in
      do {
        let q = try db.statement("INSERT OR REPLACE INTO mouse_daily(day,totals) VALUES(?,?)")
        defer { sqlite3_finalize(q) }
        for (day, data) in snapshot {
          sqlite3_reset(q)
          sqlite3_bind_int64(q, 1, Int64(day))
          let json = String(decoding: try JSONEncoder().encode(data), as: UTF8.self)
          let ok = json.withCString { s in
            sqlite3_bind_text(q, 2, s, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
              == SQLITE_OK && sqlite3_step(q) == SQLITE_DONE
          }
          guard ok else { throw StatisticsDB.Failure() }
        }
      } catch {
        DispatchQueue.main.async {
          self?.error = true
          self?.pending.formUnion(snapshot.keys)
        }
      }
    }
  }
  func flush() {
    save()
    queue.sync {}
  }
  func clear() {
    flush()
    do {
      try db?.exec("DELETE FROM mouse_daily")
      days = [:]
      error = false
    } catch { self.error = true }
  }
  func totals(_ period: UsagePeriod, model: String = "", at date: Date = Date()) -> MouseTotals {
    let range = period.days(through: date)
    var total = MouseTotals()
    for (day, models) in days where range.contains(day) {
      for (id, item) in models where model.isEmpty || id == model { total.add(item) }
    }
    return total
  }
}
