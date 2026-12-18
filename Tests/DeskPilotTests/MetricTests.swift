import AppKit
import XCTest

@testable import DeskPilot

final class MetricTests: XCTestCase {
  func testAllMetricsIndependentAndOutsidePause() {
    var p = BarPreferences()
    XCTAssertTrue(p.groups.isEmpty)
    XCTAssertEqual(p.interval, 2)
    XCTAssertFalse(Page.modules.contains(.status))
    for key in Metric.allCases {
      p.enabled = [key]
      XCTAssertEqual(p.groups, [[key]])
    }
    p.enabled = Set(Metric.allCases)
    XCTAssertEqual(p.enabled.count, 10)
    XCTAssertEqual(p.groups.count, 9)
    XCTAssertEqual(p.groups.first, [.upload, .download])
    p.split = true
    XCTAssertEqual(p.groups.count, 10)
    p.enabled.remove(.gpuTemp)
    XCTAssertTrue(p.enabled.contains(.cpuTemp))
  }
  func testCompactStatusImagesFitBothTransferRates() async {
    await MainActor.run {
      _ = NSApplication.shared
      var history = History()
      func image(_ group: [Metric]) -> NSImage {
        StatusController.image(group, history: history)
      }
      let pair: [Metric] = [.upload, .download]
      history.readings = [
        .upload: Reading(value: 9), .download: Reading(value: 8), .memory: Reading(value: 45),
      ]
      let small = image(pair)
      XCTAssertEqual(small.size.width, 60)
      XCTAssertLessThan(image([.memory]).size.width, 72)
      history.readings[.download] = Reading(value: 123400)
      let large = image(pair)
      XCTAssertEqual(large.size.width, small.size.width)
      history.readings[.upload] = Reading(value: 123400)
      history.readings[.download] = Reading(value: 8)
      XCTAssertEqual(image(pair).size, large.size)
      XCTAssertEqual(large.size.height, 22)
      XCTAssertTrue(large.isTemplate)
    }
  }
  func testIconLabelsRemainCompactAndPreserveReadings() async throws {
    try await MainActor.run {
      _ = NSApplication.shared
      let legacy = Data(
        #"{"enabled":["cpu","gpu"],"split":false,"gigabytes":false,"interval":2}"#.utf8)
      var p = try JSONDecoder().decode(BarPreferences.self, from: legacy)
      XCTAssertTrue(Metric.allCases.allSatisfy(p.usesIcon))
      let history = History.example
      for key in Metric.allCases {
        p.setIcon(false, for: key)
        let plain = StatusController.image([key], history: history, preferences: p)
        p.setIcon(true, for: key)
        let compact = StatusController.image([key], history: history, preferences: p)
        XCTAssertTrue(compact.isTemplate)
        if [.cpu, .gpu, .memory, .disk].contains(key) {
          XCTAssertLessThan(compact.size.width, plain.size.width)
          XCTAssertLessThan(compact.size.width, 60)
        } else {
          XCTAssertEqual(plain.size, compact.size)
          XCTAssertEqual(compact.size.width, 60)
        }
      }
      XCTAssertNotEqual(Metric.cpuTemp.barSymbol, Metric.gpuTemp.barSymbol)
      XCTAssertEqual(Metric.cpu.iconValue(Reading(value: 7), gb: false), "7%")
      XCTAssertEqual(Metric.gpuTemp.iconValue(nil, gb: false), "—°C")
      let capacity = Capacity(bytes: 12e9, total: 32e9)
      let used = Reading(value: capacity.percent, capacity: capacity)
      XCTAssertEqual(Metric.memory.iconValue(used, gb: true), "12.0 GB")
    }
  }
  func testPerItemStylesAndResetKeepUnrelatedSettings() throws {
    let data = Data(
      #"{"enabled":["gpu","cpu"],"split":true,"gigabytes":true,"interval":5,"iconLabels":false}"#
        .utf8)
    var p = try JSONDecoder().decode(BarPreferences.self, from: data)
    XCTAssertFalse(p.usesIcon(.cpu))
    XCTAssertTrue(p.usesIcon(.download))
    p.tariff = EnergyTariff(flat: 0.62)
    p.recordEnergy = true
    let original = p
    for key in Metric.allCases {
      let before = p
      p.setIcon(!p.usesIcon(key), for: key)
      for other in Metric.allCases where other != key {
        XCTAssertEqual(p.usesIcon(other), before.usesIcon(other))
      }
    }
    p.width = .compact
    let restored = try JSONDecoder().decode(BarPreferences.self, from: JSONEncoder().encode(p))
    XCTAssertEqual(p, restored)
    p.resetDisplay()
    XCTAssertTrue(Metric.allCases.allSatisfy(p.usesIcon))
    XCTAssertEqual(p.width, .comfortable)
    XCTAssertEqual(p.groups, original.groups)
    XCTAssertEqual(p.sampled, original.sampled)
    XCTAssertEqual(p.interval, 5)
    XCTAssertTrue(p.split && p.gigabytes && p.recording)
    XCTAssertEqual(p.tariff, original.tariff)
  }
  func testCompactUsesTheLongerNetworkLine() async {
    await MainActor.run {
      _ = NSApplication.shared
      var p = BarPreferences()
      p.width = .compact
      let pair: [Metric] = [.upload, .download]
      var h = History()
      h.readings = [.upload: Reading(value: 8), .download: Reading(value: 9)]
      let small = StatusController.image(pair, history: h, preferences: p)
      h.readings[.download] = Reading(value: 123400)
      let big = StatusController.image(pair, history: h, preferences: p)
      XCTAssertGreaterThan(big.size.width, small.size.width)
      h.readings = [.upload: Reading(value: 123400), .download: Reading(value: 8)]
      XCTAssertEqual(StatusController.image(pair, history: h, preferences: p).size, big.size)
      p.resetDisplay()
      XCTAssertEqual(p.width, .comfortable)
    }
  }
  func testLegacyWidthsAndGlobalPresetsRoundTrip() throws {
    let legacy = Data(
      #"{"enabled":["cpu","gpu"],"split":false,"gigabytes":true,"interval":5,"totalWidth":273,"widths":{"cpu":77,"memory":59,"disk":32,"upload-download":160}}"#
        .utf8)
    var p = try JSONDecoder().decode(BarPreferences.self, from: legacy)
    XCTAssertEqual(p.width, .comfortable)
    p.setIcon(false, for: .gpu)
    for size in MetricWidth.allCases {
      p.width = size
      XCTAssertEqual(p.enabled, [.cpu, .gpu])
      XCTAssertFalse(p.usesIcon(.gpu))
      XCTAssertTrue(p.gigabytes)
      XCTAssertEqual(p.interval, 5)
      let data = try JSONEncoder().encode(p)
      XCTAssertEqual(try JSONDecoder().decode(BarPreferences.self, from: data), p)
      XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("widths"))
    }
    p.resetDisplay()
    XCTAssertEqual(p.width, .comfortable)
    XCTAssertTrue(p.usesIcon(.gpu))
  }
  func testAutomaticMigratesToCompactWithoutLosingSettings() throws {
    let json = #"{"enabled":["cpu"],"split":true,"gigabytes":false,"interval":5,"widthMode":"automatic"}"#
    let p = try JSONDecoder().decode(BarPreferences.self, from: Data(json.utf8))
    XCTAssertEqual(p.width, .compact)
    XCTAssertEqual(p.enabled, [.cpu])
    XCTAssertEqual(p.interval, 5)
    XCTAssertTrue(p.split)
  }

  func testComfortableMatchesFullScaleWithoutJitter() async {
    await MainActor.run {
      _ = NSApplication.shared
      var p = BarPreferences()
      var h = History()
      for key in [Metric.cpu, .gpu, .memory, .disk] {
        for icon in [true, false] {
          p.setIcon(icon, for: key)
          func width(_ mode: MetricWidth, _ value: Double) -> CGFloat {
            p.width = mode
            h.readings[key] = Reading(value: value)
            return StatusController.image([key], history: h, preferences: p).size.width
          }
          let full = width(.compact, 100)
          XCTAssertLessThan(width(.compact, 4), width(.compact, 45))
          XCTAssertLessThan(width(.compact, 45), full)
          for value in [0.0, 4, 45, 99, 100] {
            XCTAssertEqual(width(.comfortable, value), full)
            XCTAssertEqual(width(.spacious, value), full + 16)
          }
        }
      }
      p.gigabytes = true
      p.width = .comfortable
      XCTAssertEqual(StatusController.image([.memory], history: h, preferences: p).size.width, 60)
    }
  }

  func testFixedWidthsNeverChangeWithReadingsOrUnits() async {
    await MainActor.run {
      _ = NSApplication.shared
      var p = BarPreferences()
      XCTAssertEqual(p.width, .comfortable)
      XCTAssertEqual(MetricWidth.allCases.map(\.title), ["紧凑", "舒适", "宽松"])
      for size in [MetricWidth.comfortable, .spacious] {
        p.width = size
        p.enabled = Set(Metric.allCases)
        for split in [false, true] {
          p.split = split
          for icons in [false, true] {
            for key in Metric.allCases { p.setIcon(icons, for: key) }
            let empty = StatusController.images(history: History(), preferences: p)
            for value in [0.0, 1, 99, 100, 123456, 1_234_567] {
              var h = History()
              for metric in Metric.allCases {
                h.readings[metric] = Reading(value: value)
              }
              let images = StatusController.images(history: h, preferences: p)
              XCTAssertEqual(images.count, p.groups.count)
              XCTAssertEqual(images.map(\.size), empty.map(\.size))
            }
          }
        }
      }
      XCTAssertTrue(GraphicsCard.image.isTemplate)
      XCTAssertEqual(Metric.gpu.barSymbol, GraphicsCard.name)
      XCTAssertEqual(Metric.gpuTemp.barSymbol, GraphicsCard.name)
    }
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
