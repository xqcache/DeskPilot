import Foundation
import SQLite3

struct EnergyTariff: Codable, Equatable {
  var split = false
  var flat: Double?
  var peak: Double?
  var valley: Double?
  var start = 22 * 60
  var end = 8 * 60

  var valid: Bool {
    let prices = [flat, peak, valley].compactMap { $0 }
    return prices.allSatisfy { $0.isFinite && $0 >= 0 && $0 < 10000 }
      && (0..<1440).contains(start) && (0..<1440).contains(end) && (!split || start != end)
      && (split ? peak != nil && valley != nil : flat != nil)
  }
  func isValley(_ date: Date, calendar: Calendar = .current) -> Bool {
    let time = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    return start < end ? (start..<end).contains(time) : time >= start || time < end
  }
  func rate(at date: Date, calendar: Calendar = .current) -> Double? {
    guard valid else { return nil }
    return split ? (isValley(date, calendar: calendar) ? valley : peak) : flat
  }
  func hourly(watts: Double, at date: Date) -> Double? {
    rate(at: date).map { watts * $0 / 1000 }
  }

}

struct EnergyDay: Equatable {
  var seconds = 0.0
  var kWh = 0.0
  var cost = 0.0
  var pricedSeconds = 0.0
  var peakWatts = 0.0
  var meanWatts: Double? { seconds > 0 ? kWh * 3_600_000 / seconds : nil }
  var charge: Double? { pricedSeconds > 0 ? cost : nil }
  var partial: Bool { pricedSeconds > 0 && pricedSeconds + 0.001 < seconds }
  mutating func add(_ part: Self) {
    seconds += part.seconds
    kWh += part.kWh
    cost += part.cost
    pricedSeconds += part.pricedSeconds
    peakWatts = max(peakWatts, part.peakWatts)
  }
  static func money(_ amount: Double?) -> String {
    guard let amount else { return "—" }
    if amount > 0 && amount < 0.001 { return "< ¥0.001" }
    return String(format: "¥%.3f", amount)
  }
  var usage: String {
    if kWh > 0 && kWh < 0.001 { return String(format: "%.2f Wh", kWh * 1000) }
    return String(format: L("%.3f 度"), kWh)
  }
}

enum EnergyPeriod: String, CaseIterable {
  case today = "今天"
  case week = "本周"
  case month = "本月"
  case year = "今年"
  var component: Calendar.Component {
    switch self {
    case .today: return .day
    case .week: return .weekOfYear
    case .month: return .month
    case .year: return .year
    }
  }
}

struct EnergySummary {
  var total = EnergyDay()
  var count = 0
  var pricedDays = 0
  var daily: Double? { pricedDays > 0 ? total.cost / Double(pricedDays) : nil }
  init(_ days: [Date: EnergyDay], period: EnergyPeriod, now: Date, calendar: Calendar = .current) {
    var cal = calendar
    cal.firstWeekday = 2
    guard let range = cal.dateInterval(of: period.component, for: now) else { return }
    for (date, day) in days
    where date >= range.start && date < range.end && date <= now && day.seconds > 0 {
      count += 1
      total.add(day)
      if day.charge != nil { pricedDays += 1 }
    }
  }
}

// Each interval is bounded by two valid samples. Never bridge sleep, missing
// readings or a restart. Split at local minute boundaries for exact tariff changes.
struct EnergyMeter {
  private var previous: (date: Date, watts: Double)?
  mutating func reset() { previous = nil }
  mutating func accept(
    _ watts: Double?, at date: Date, tariff: EnergyTariff, maxGap: Double,
    calendar: Calendar = .current
  ) -> [Date: EnergyDay] {
    guard let watts, watts.isFinite, watts > 0 else {
      reset()
      return [:]
    }
    defer { previous = (date, watts) }
    guard let old = previous else { return [:] }
    let elapsed = date.timeIntervalSince(old.date)
    guard elapsed > 0, elapsed <= maxGap else { return [:] }
    var result = [Date: EnergyDay]()
    var t = old.date
    func value(_ d: Date) -> Double {
      old.watts + (watts - old.watts) * (d.timeIntervalSince(old.date) / elapsed)
    }
    while t < date {
      let until = min(date, calendar.dateInterval(of: .minute, for: t)?.end ?? date)
      guard until > t else { break }
      let seconds = until.timeIntervalSince(t)
      let energy = (value(t) + value(until)) * 0.5 * seconds / 3_600_000
      let rate = tariff.rate(at: t, calendar: calendar)
      let part = EnergyDay(
        seconds: seconds, kWh: energy, cost: energy * (rate ?? 0),
        pricedSeconds: rate == nil ? 0 : seconds, peakWatts: max(value(t), value(until)))
      guard let hour = calendar.dateInterval(of: .hour, for: t)?.start else { break }
      result[hour, default: EnergyDay()].add(part)
      t = until
    }
    return result
  }
}

// Keep the daily summaries for the whole history and the latest day's
// hourly bins for the “today” graph. No individual readings go to disk.
struct EnergyHistory {
  private(set) var days = [Date: EnergyDay]()
  private(set) var hours = [Date: EnergyDay]()
  private var latest: Date?
  mutating func add(_ part: EnergyDay, hour: Date, calendar: Calendar = .current) {
    let date = calendar.startOfDay(for: hour)
    days[date, default: EnergyDay()].add(part)
    if latest == nil || date > (latest ?? date) {
      latest = date
      hours.removeAll(keepingCapacity: true)
    }
    if date == latest { hours[hour, default: EnergyDay()].add(part) }
  }
}

// Owned by the sampling queue. Save hourly totals, including the last hour
// before midnight even when the UI has already advanced to the next day.
final class EnergyLedger {
  private let db: StatisticsDB
  private(set) var history = EnergyHistory()
  var days: [Date: EnergyDay] { history.days }
  private var dirty = [Date: EnergyDay]()
  private var lastSave = Date.distantPast
  private var meter = EnergyMeter()
  init(url: URL = StatisticsDB.url, readOnly: Bool = false) throws {
    db = try StatisticsDB(url: url, readOnly: readOnly)
    if readOnly {
      // Other features can create the database before energy tracking is enabled.
      let query = try db.statement(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name='energy_hours'")
      defer { sqlite3_finalize(query) }
      switch sqlite3_step(query) {
      case SQLITE_DONE: return
      case SQLITE_ROW: break
      default: throw StatisticsDB.Failure()
      }
    } else {
      try db.exec(
        """
        CREATE TABLE IF NOT EXISTS energy_hours (
          hour INTEGER PRIMARY KEY, seconds REAL NOT NULL, kwh REAL NOT NULL, cost REAL NOT NULL,
          priced_seconds REAL NOT NULL, peak REAL NOT NULL);
        """)
    }
    let stmt = try db.statement(
      "SELECT hour,seconds,kwh,cost,priced_seconds,peak FROM energy_hours ORDER BY hour")
    defer { sqlite3_finalize(stmt) }
    while true {
      let code = sqlite3_step(stmt)
      if code == SQLITE_DONE { break }
      guard code == SQLITE_ROW else { throw StatisticsDB.Failure() }
      let hour = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 0))
      let part = EnergyDay(
        seconds: sqlite3_column_double(stmt, 1), kWh: sqlite3_column_double(stmt, 2),
        cost: sqlite3_column_double(stmt, 3),
        pricedSeconds: sqlite3_column_double(stmt, 4), peakWatts: sqlite3_column_double(stmt, 5))
      history.add(part, hour: hour)
    }
  }
  func record(_ watts: Double?, at date: Date, tariff: EnergyTariff, interval: Int) throws {
    let parts = meter.accept(watts, at: date, tariff: tariff, maxGap: Double(interval * 3 + 1))
    for hour in parts.keys.sorted() {
      guard let part = parts[hour] else { continue }
      history.add(part, hour: hour)
      dirty[hour, default: EnergyDay()].add(part)
    }
    if abs(date.timeIntervalSince(lastSave)) >= 60 && !dirty.isEmpty {
      try save()
      lastSave = date
    }
  }
  func pause() throws {
    meter.reset()
    try save()
  }
  private func save() throws {
    guard !dirty.isEmpty else { return }
    let stmt = try db.statement(
      """
      INSERT INTO energy_hours (hour,seconds,kwh,cost,priced_seconds,peak) VALUES(?,?,?,?,?,?)
      ON CONFLICT(hour) DO UPDATE SET seconds=seconds+excluded.seconds, kwh=kwh+excluded.kwh,
        cost=cost+excluded.cost, priced_seconds=priced_seconds+excluded.priced_seconds,
        peak=max(peak,excluded.peak)
      """
    )
    defer { sqlite3_finalize(stmt) }
    try db.exec("BEGIN IMMEDIATE")
    var committed = false
    defer { if !committed { try? db.exec("ROLLBACK") } }
    for (hour, entry) in dirty {
      sqlite3_reset(stmt)
      sqlite3_bind_int64(stmt, 1, Int64(hour.timeIntervalSince1970))
      for (i, v) in [entry.seconds, entry.kWh, entry.cost, entry.pricedSeconds, entry.peakWatts]
        .enumerated()
      {
        sqlite3_bind_double(stmt, Int32(i + 2), v)
      }
      guard sqlite3_step(stmt) == SQLITE_DONE else { throw StatisticsDB.Failure() }
    }
    try db.exec("COMMIT")
    committed = true
    dirty.removeAll()
  }
}
