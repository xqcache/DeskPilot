import SQLite3
import XCTest

@testable import DeskPilot

final class EnergyTests: XCTestCase {
  private var cal: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
    return c
  }
  private func date(_ d: Int, _ hour: Int = 0, _ min: Int = 0, _ sec: Int = 0) -> Date {
    cal.date(
      from: DateComponents(year: 2026, month: 12, day: d, hour: hour, minute: min, second: sec))!
  }
  func testStatisticsTablesAreCreatedByTheirOwners() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("statistics.sqlite3")
    let db = try StatisticsDB(url: url)
    func tables() throws -> Set<String> {
      let query = try db.statement("SELECT name FROM sqlite_master WHERE type='table'")
      defer { sqlite3_finalize(query) }
      var result = Set<String>()
      while sqlite3_step(query) == SQLITE_ROW {
        result.insert(String(cString: sqlite3_column_text(query, 0)))
      }
      return result
    }
    XCTAssertTrue(try tables().isEmpty)
    let mouse = MouseUsage()
    mouse.load(url)
    XCTAssertTrue(try EnergyLedger(url: url, readOnly: true).days.isEmpty)
    XCTAssertEqual(try tables(), ["mouse_daily"])
    try db.prepareRemote()
    XCTAssertEqual(try tables(), ["mouse_daily", "remote_daily"])
    _ = try EnergyLedger(url: url)
    XCTAssertEqual(try tables(), ["mouse_daily", "remote_daily", "energy_hours"])
  }
  func testPreviouslySavedPreferencesAndOptIn() throws {
    let data = Data(#"{"enabled":["cpu"],"interval":2,"split":false,"gigabytes":false}"#.utf8)
    var p = try JSONDecoder().decode(BarPreferences.self, from: data)
    XCTAssertFalse(p.recording)
    XCTAssertNil(p.pricing.rate(at: Date()))
    XCTAssertEqual(p.sampled, [.cpu])
    p.enabled = [.cost]
    XCTAssertFalse(p.recording)
    XCTAssertEqual(p.sampled, [.cost, .power])
    p.enabled = []
    p.recordEnergy = true
    XCTAssertEqual(p.sampled, [.power, .cost])
    XCTAssertTrue(p.groups.isEmpty)
    p.tariff = EnergyTariff(flat: 0.62)
    XCTAssertTrue(p.valid)
    XCTAssertEqual(p, try JSONDecoder().decode(BarPreferences.self, from: JSONEncoder().encode(p)))
    XCTAssertEqual(try XCTUnwrap(p.pricing.hourly(watts: 50, at: Date())), 0.031, accuracy: 1e-9)
    XCTAssertFalse(EnergyTariff(flat: -0.2).valid)
    XCTAssertFalse(EnergyTariff(split: true, peak: 1, valley: 0.3, start: 111, end: 111).valid)
    XCTAssertTrue(EnergyTariff(flat: 0).valid)
    XCTAssertTrue(EnergyTariff(flat: 0.6, start: 111, end: 111).valid)
  }
  func testPeakAndValleyAndMidnight() throws {
    let tariff = EnergyTariff(split: true, peak: 1, valley: 0.3)
    XCTAssertEqual(tariff.rate(at: date(17, 8), calendar: cal), 1)
    XCTAssertEqual(tariff.rate(at: date(17, 22), calendar: cal), 0.3)
    XCTAssertEqual(tariff.rate(at: date(17, 7, 59), calendar: cal), 0.3)
    var daytime = tariff
    daytime.start = 9 * 60
    daytime.end = 15 * 60
    XCTAssertEqual(daytime.rate(at: date(17, 11), calendar: cal), 0.3)
    XCTAssertEqual(daytime.rate(at: date(17, 15), calendar: cal), 1)
    var m = EnergyMeter()
    _ = m.accept(1000, at: date(17, 21, 59, 58), tariff: tariff, maxGap: 6, calendar: cal)
    let items = m.accept(1000, at: date(17, 22, 0, 3), tariff: tariff, maxGap: 6, calendar: cal)
    XCTAssertEqual(items.count, 2)
    var d = try XCTUnwrap(items[date(17, 21)])
    d.add(try XCTUnwrap(items[date(17, 22)]))
    XCTAssertEqual(d.kWh, 5 / 3600.0, accuracy: 1e-10)
    XCTAssertEqual(d.cost, 2.9 / 3600.0, accuracy: 1e-10)
    XCTAssertTrue(
      m.accept(50, at: date(17, 23, 59, 59), tariff: tariff, maxGap: 6, calendar: cal).isEmpty)
    let split = m.accept(150, at: date(18, 0, 0, 1), tariff: tariff, maxGap: 6, calendar: cal)
    XCTAssertEqual(split.count, 2)
    XCTAssertEqual(try XCTUnwrap(split[date(17, 23)]?.meanWatts), 75, accuracy: 1e-8)
    XCTAssertEqual(try XCTUnwrap(split[date(18)]?.meanWatts), 125, accuracy: 1e-8)
    XCTAssertTrue(m.accept(nil, at: date(18, 0, 0, 2), tariff: tariff, maxGap: 6).isEmpty)
    XCTAssertTrue(m.accept(50, at: date(18, 0, 0, 3), tariff: tariff, maxGap: 6).isEmpty)
    m.reset()
    XCTAssertTrue(m.accept(50, at: date(18, 0, 0, 4), tariff: tariff, maxGap: 6).isEmpty)
  }
  func testCalendarTotalsAndUnpricedDays() {
    let known = EnergyDay(seconds: 3600, kWh: 1, cost: 0.5, pricedSeconds: 3600)
    let unpriced = EnergyDay(seconds: 3600, kWh: 1)
    let days = [
      date(1): known, date(13): known, date(14): unpriced, date(18): known, date(20): known,
    ]
    func summary(_ p: EnergyPeriod) -> EnergySummary {
      EnergySummary(days, period: p, now: date(18, 12), calendar: cal)
    }
    XCTAssertEqual(summary(.today).total.kWh, 1)
    XCTAssertEqual(summary(.week).total.kWh, 2)
    XCTAssertEqual(summary(.week).pricedDays, 1)
    XCTAssertTrue(summary(.week).total.partial)
    XCTAssertEqual(summary(.week).daily, 0.5)
    XCTAssertEqual(summary(.month).total.cost, 1.5)
    XCTAssertEqual(summary(.year).count, 4)
    XCTAssertNil(unpriced.charge)
  }
  func testHourlyDailyAndMonthlyCharts() {
    var history = EnergyHistory()
    let entry = EnergyDay(seconds: 1800, kWh: 0.02, cost: 0.01, pricedSeconds: 1800)
    for hour in [date(1, 11), date(14, 18), date(18, 9), date(18, 11), date(18, 11)] {
      history.add(entry, hour: hour, calendar: cal)
    }
    func bars(_ period: EnergyPeriod) -> [EnergyBin] {
      EnergyBin.series(history, period: period, now: date(18, 12), calendar: cal)
    }
    let today = bars(.today)
    XCTAssertEqual(today.count, 24)
    XCTAssertEqual(today[9].total.meanWatts, 40)
    XCTAssertNil(today[10].total.charge)
    XCTAssertEqual(today[11].total.charge, 0.02)
    XCTAssertEqual(bars(.week).count, 7)
    XCTAssertEqual(bars(.week)[0].total.charge, 0.01)
    XCTAssertEqual(bars(.week)[4].total.charge, 0.03)
    XCTAssertEqual(bars(.month).count, 31)
    XCTAssertEqual(bars(.month)[17].total.kWh, 0.06)
    XCTAssertEqual(bars(.year).count, 12)
    XCTAssertEqual(bars(.year)[11].total.kWh, 0.10, accuracy: 1e-8)
  }
  func testSQLiteMigrationAndIndependentStatistics() throws {
    let id = UUID().uuidString
    let dir = FileManager.default.temporaryDirectory.appending(path: id)
    let url = dir.appending(path: "statistics.sqlite3")
    let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
    defer {
      defaults.removePersistentDomain(forName: id)
      try? FileManager.default.removeItem(at: dir)
    }
    let legacy = "remoteDailyUsage.v1"
    let data = try JSONEncoder().encode([
      20_261_218: RemoteTotals(samples: 16000, sessions: 1, presses: ["返回": 2])
    ])
    defaults.set(data, forKey: legacy)
    let remote = RemoteUsage(defaults, url: url)
    remote.setRecording(true)
    remote.flush()
    XCTAssertNil(defaults.data(forKey: legacy))
    let start = date(18, 12)
    XCTAssertEqual(remote.totals(.day, at: start).count, 2)
    XCTAssertTrue(try EnergyLedger(url: url, readOnly: true).days.isEmpty)
    let ledger = try EnergyLedger(url: url)
    try ledger.record(180, at: start, tariff: EnergyTariff(), interval: 2)
    try ledger.record(180, at: start.addingTimeInterval(2), tariff: EnergyTariff(), interval: 2)
    let day = Calendar.current.startOfDay(for: start)
    XCTAssertNil(ledger.days[day]?.charge)
    try ledger.record(
      180, at: start.addingTimeInterval(4), tariff: EnergyTariff(flat: 0.5), interval: 2)
    remote.press([.back], at: start)
    remote.flush()
    try ledger.pause()
    try ledger.record(
      180, at: start.addingTimeInterval(5), tariff: EnergyTariff(flat: 0.5), interval: 2)
    let saved = try EnergyLedger(url: url, readOnly: true)
    let d = try XCTUnwrap(saved.days[day])
    XCTAssertEqual(d.seconds, 4)
    XCTAssertEqual(saved.history.hours.count, 1)
    XCTAssertEqual(saved.history.hours.values.first?.seconds, 4)
    XCTAssertEqual(d.cost, 0.00005, accuracy: 1e-10)
    XCTAssertTrue(d.partial)
    defaults.set(data, forKey: legacy)
    let replay = RemoteUsage(defaults, url: url)
    replay.setRecording(true)
    replay.flush()
    XCTAssertEqual(replay.totals(.all, at: start).count, 3)
    XCTAssertEqual(replay.totals(.all, at: start).sessions, 1)
    XCTAssertEqual(replay.totals(.all, at: start).samples, 16000)
    defaults.set(data, forKey: legacy)
    let failed = RemoteUsage(defaults, url: dir)
    failed.setRecording(true)
    failed.flush()
    XCTAssertTrue(failed.storageIssue)
    XCTAssertEqual(defaults.data(forKey: legacy), data)
  }
}
