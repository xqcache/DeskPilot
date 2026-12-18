import XCTest

@testable import DeskPilot

final class MetricTests: XCTestCase {
  func testAllEightIndependentAndOutsidePause() {
    var p = BarPreferences()
    XCTAssertTrue(p.groups.isEmpty)
    XCTAssertEqual(p.interval, 2)
    XCTAssertFalse(Page.modules.contains(.status))
    for key in Metric.allCases {
      p.enabled = [key]
      XCTAssertEqual(p.groups, [[key]])
    }
    p.enabled = Set(Metric.allCases)
    XCTAssertEqual(p.enabled.count, 8)
    XCTAssertEqual(p.groups.count, 7)
    XCTAssertEqual(p.groups.first, [.upload, .download])
    p.split = true
    XCTAssertEqual(p.groups.count, 8)
    p.enabled.remove(.gpuTemp)
    XCTAssertTrue(p.enabled.contains(.cpuTemp))
  }
  func testSamplesAndCounterReset() {
    let first = SystemSampler.Traffic(sent: 1000, received: 0)
    let next = SystemSampler.Traffic(sent: 201000, received: 4_800_000)
    XCTAssertEqual(next.rate(since: first, elapsed: 2).up, 100)
    XCTAssertEqual(next.rate(since: first, elapsed: 2).down, 2400)
    XCTAssertEqual(first.rate(since: next, elapsed: 2).down, 0)
    XCTAssertEqual(next.rate(since: first, elapsed: 0).up, 0)
    XCTAssertEqual(SystemSampler.utilization([15, 15, 90, 10], [10, 10, 0, 10]), 10)
    XCTAssertNil(SystemSampler.utilization([0, 0, 0, 0], [0, 0, 0, 0]))
    XCTAssertEqual(SystemSampler.utilization([1, 0, 2, 0], [UInt32.max, 0, 0, 0]), 50)
  }
  func testDiskIsFreeAndMemoryUnitIsSelectable() {
    let c = Capacity(bytes: 620e9, total: 1e12, name: "Macintosh HD")
    let free = Reading(value: c.percent, capacity: c)
    XCTAssertEqual(Metric.disk.label(free, gb: true), "磁盘剩余: %62")
    XCTAssertEqual(c.description, "620.0 GB / 1000.0 GB")
    let m = Capacity(
      bytes: 16.2 * 1_073_741_824, total: 36 * 1_073_741_824, unitBytes: 1_073_741_824)
    let reading = Reading(value: m.percent, capacity: m)
    XCTAssertEqual(Metric.memory.label(reading, gb: true), "MEM: 16.2 GB")
    XCTAssertEqual(Metric.memory.label(reading, gb: false), "MEM: %45")
    XCTAssertEqual(Metric.cpu.label(Reading(value: 10), gb: false), "CPU: %10")
    XCTAssertEqual(Metric.speed(2400), "2.4 MB/s")
    XCTAssertEqual(Metric.speed(0), "0 KB/s")
  }
  func testMissingTemperatureAndDistinctPeak() {
    XCTAssertNil(Reading.temperature([0, 129, .nan]))
    XCTAssertEqual(Metric.cpuTemp.value(nil), "—")
    var h = History()
    h.accept([.cpuTemp: Reading.temperature([42, 58])!], enabled: [.cpuTemp], at: 1)
    h.accept([.cpuTemp: Reading.temperature([50, 60])!], enabled: [.cpuTemp], at: 2)
    XCTAssertEqual(h.readings[.cpuTemp]?.hottest, 60)
    XCTAssertEqual(h.peak(.cpuTemp), 55)
    XCTAssertEqual(h.average(.cpuTemp), 52.5)
  }
  func testHistoryIsTimeBoundedAndClearsDisabledMetrics() {
    var h = History()
    for i in 0...100 {
      h.accept(
        [.cpu: Reading(value: Double(i)), .memory: Reading(value: 12)], enabled: [.cpu],
        at: Double(i))
    }
    XCTAssertNil(h.points[.memory])
    XCTAssertEqual(h.points[.cpu]?.count, 61)
    XCTAssertEqual(h.average(.cpu), 70)
    h.accept([:], enabled: [.cpu], at: 161)
    XCTAssertNil(h.peak(.cpu))
    XCTAssertNil(h.readings[.cpu])
    h.accept([:], enabled: [], at: 162)
    XCTAssertTrue(h.points.isEmpty)
  }
  func testSettingsBackup() throws {
    var archive = Archive(prefs: Preferences(), tree: MenuTree(), rules: [])
    func restore() throws -> Archive {
      try JSONDecoder().decode(Archive.self, from: JSONEncoder().encode(archive))
    }
    XCTAssertNil(try restore().prefs.bar)
    archive.prefs.bar = BarPreferences(
      enabled: [.cpu, .cpuTemp, .disk], split: true, gigabytes: true, interval: 5)
    let restored = try restore()
    XCTAssertEqual(restored.prefs.bar, archive.prefs.bar)
    try restored.validate()
    archive.prefs.bar?.interval = 0
    XCTAssertThrowsError(try archive.validate())
  }
}
