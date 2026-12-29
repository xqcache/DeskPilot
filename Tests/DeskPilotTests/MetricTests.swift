import AppKit
import XCTest

@testable import DeskPilot

final class MetricTests: XCTestCase {
  func testNetworkRankingIsShortLivedAndClearedOnDismiss() {
    let feed = StatusController()
    defer { feed.stop() }
    feed.setDashboardVisible(true)
    let cache = feed.recentRanking
    let sample = NetworkRanking(download: [], upload: [], forwardedUp: 42)
    XCTAssertNil(cache.latest(now: 10))
    cache.store(sample, now: 10)
    XCTAssertEqual(cache.latest(now: 12)?.forwardedUp, 42)
    XCTAssertNil(cache.latest(now: 16))
    cache.store(sample)
    feed.setDashboardVisible(false)
    XCTAssertNil(cache.latest())
  }

  func testDashboardStyleKeepsExistingSamplingAndOverrides() throws {
    XCTAssertEqual(BarPreferences().presentation, .gauges)
    let legacy = Data(#"{"enabled":["cpu","memory"],"split":false,"gigabytes":true,"interval":2}"#.utf8)
    var prefs = try JSONDecoder().decode(BarPreferences.self, from: legacy)
    XCTAssertEqual(prefs.presentation, .symbols)
    prefs.setIcon(false, for: .memory)
    prefs.devices = [BatteryDevice(id: "demo", name: "Mouse")]
    let original = prefs
    for style in BarStyle.allCases {
      prefs.presentation = style
      XCTAssertEqual(prefs.sampled, original.sampled)
      XCTAssertEqual(prefs.groups, original.groups)
      XCTAssertEqual(prefs.visibleDevices, original.visibleDevices)
      XCTAssertEqual(prefs.usesIcon(.cpu), style != .text)
      XCTAssertFalse(prefs.usesIcon(.memory))
      let encoded = try JSONEncoder().encode(prefs)
      XCTAssertEqual(try JSONDecoder().decode(BarPreferences.self, from: encoded), prefs)
    }
    prefs.resetDisplay()
    XCTAssertEqual(prefs.presentation, .gauges)
    XCTAssertTrue(prefs.usesIcon(.memory))
    XCTAssertEqual(prefs.sampled, original.sampled)
  }

  func testDashboardImagesRenderInEveryStyle() async {
    await MainActor.run {
      _ = NSApplication.shared
      var prefs = BarPreferences(style: .gauges)
      prefs.enabled = Set(Metric.allCases)
      for style in BarStyle.allCases {
        prefs.presentation = style
        for width in MetricWidth.allCases {
          prefs.width = width
          for group in prefs.groups {
            let image = StatusController.image(group, history: .example, preferences: prefs)
            XCTAssertEqual(image.isTemplate, style != .gauges)
            XCTAssertNotNil(image.tiffRepresentation)
            if width != .compact {
              XCTAssertEqual(image.size, StatusController.image(group, history: History(), preferences: prefs).size)
            }
          }
        }
      }
    }
  }

  func testRankedProcessesKeepSpacesAndIgnoreInvalidSamples() {
    let rows = RankedProcess.parse("""
        2  5.8 /Applications/Another App
        3  112.3 /Applications/Test App.app/Contents/MacOS/Test App
        4  nan ignored
        5  0 idle
        broken
      """)
    XCTAssertEqual(rows.map(\.id), [3, 2])
    XCTAssertEqual(rows.map(\.name), ["Test App", "Another App"])
    XCTAssertEqual(rows.first?.value, 112.3)
    XCTAssertEqual(RankedProcess.parse((1...20).map { "\($0) \($0) app" }.joined(separator: "\n")).count, 10)
  }

  func testStalledNetworkProcessIsTerminated() async throws {
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/bin/sleep")
    child.arguments = ["5"]
    let start = ProcessInfo.processInfo.systemUptime
    let result = await NetworkRanking.read(child, timeout: 0.15)
    XCTAssertNil(result)
    XCTAssertGreaterThan(child.processIdentifier, 0)
    XCTAssertFalse(child.isRunning)
    XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 3)
  }

  func testNetworkFallbackRanksBothDirectionsAndMarksExternalOnly() async throws {
    var calls = [Int]()
    let result = await NetworkRanking.sample(seconds: 5, ports: [1082]) { seconds, ports in
      calls.append(seconds)
      guard ports.isEmpty else { return nil }
      let header = ",bytes_in,bytes_out,\n"
      return NetworkRanking.parse(header + header + "A.12,1200000,10,\nB.23,9,25000,", seconds: seconds)
    }
    let snapshot = try XCTUnwrap(result)
    XCTAssertEqual(calls, [5, 1])
    XCTAssertTrue(snapshot.externalOnly)
    XCTAssertEqual(snapshot.download.first?.id, 12)
    XCTAssertEqual(snapshot.download.first?.value, 1200)
    XCTAssertEqual(snapshot.upload.first?.id, 23)
    XCTAssertEqual(snapshot.upload.first?.value, 25)
  }

  func testNetworkFallbackSkipsIdleSuccessAndCancelledRequests() async {
    var calls = 0
    let idle = await NetworkRanking.sample(seconds: 1, ports: [1082]) { _, _ in
      calls += 1
      return NetworkRanking(download: [], upload: [])
    }
    XCTAssertEqual(calls, 1)
    XCTAssertEqual(idle?.externalOnly, false)
    let task = Task {
      await NetworkRanking.sample(seconds: 1, ports: [1082]) { _, ports in
        XCTAssertFalse(ports.isEmpty)
        withUnsafeCurrentTask { $0?.cancel() }
        return nil
      }
    }
    let cancelled = await task.value
    XCTAssertNil(cancelled)
  }

  func testNetworkRankingDiscardsFirstFrameAndRanksDirectionsSeparately() throws {
    let sample = try XCTUnwrap(NetworkRanking.parse("""
      ,bytes_in,bytes_out,
      Old.7,700000000,900000000,
      ,bytes_in,bytes_out,
      Test App, v1.0.22,4000000,250,
      Helper.8,500,20000,
      Download.19,1000,0,
      Upload.12,0,4000,
      Idle.15,0,0,
      Invalid.0,4500000,0,
      Bad.4,-100,0,
      broken
      """, seconds: 2))
    XCTAssertEqual(sample.download.map(\.id), [22, 19, 8])
    XCTAssertEqual(sample.upload.map(\.id), [8, 12, 22])
    XCTAssertEqual(sample.download.first?.name, "Test App, v1.0")
    XCTAssertEqual(Metric.speed(sample.download.first?.value), "2.0 MB/s")
    XCTAssertEqual(Metric.speed(sample.upload.first?.value), "10 KB/s")
    XCTAssertEqual(Metric.speed(sample.upload.last?.value), "125 B/s")
  }

  func testLocalProxyClientsAndTunnelForwardingAreSeparate() throws {
    let ports = NetworkRanking.localPorts([
      "HTTPEnable": 1, "HTTPProxy": "127.0.0.1", "HTTPPort": 1082,
      "HTTPSEnable": 1, "HTTPSProxy": "proxy.example", "HTTPSPort": 8000,
      "SOCKSEnable": 0, "SOCKSProxy": "localhost", "SOCKSPort": 1080])
    XCTAssertEqual(ports, [1082])
    let sample = try XCTUnwrap(NetworkRanking.parse("""
      ,interface,bytes_in,bytes_out,
      App.42,,700000000,4500,
      ,interface,bytes_in,bytes_out,
      App.42,,9000000,4500,
      tcp4 127.0.0.1:40001<->127.0.0.1:1082,lo0,,,
      tcp4 127.0.0.1:43210<->127.0.0.1:1082,lo0,6000000,2000,
      tcp4 127.0.0.1:9999<->127.0.0.1:4444,lo0,1000000,500,
      tcp4 192.0.2.2:3222<->192.0.2.3:443,utun5,2000000,2000,
      Other.43,,40000,2000,
      tcp6 [::1]:1234<->[::1]:1082,lo0,40000,2000,
      Proxy.54,,5000,6200000,
      tcp4 127.0.0.1:1082<->127.0.0.1:43210,lo0,2000,6000000,
      tcp4 192.0.2.2:3211<->192.0.2.4:443,en1,6100000,4000,
      Extension.55,,2100000,4000,
      udp4 192.0.2.2:1133<->192.0.2.3:443,en1,,,
      udp4 192.0.2.2:3333<->192.0.2.3:443,en1,2100000,4000,
      """, seconds: 2, proxyPorts: ports, isTunnel: { $0 == 55 }))
    XCTAssertEqual(sample.download.map(\.id), [42, 43])
    XCTAssertEqual(sample.download.map(\.value), [4000, 20])
    XCTAssertEqual(sample.upload.map(\.value), [2, 1])
    XCTAssertEqual(sample.forwardedDown, 4100)
    XCTAssertEqual(sample.forwardedUp, 4)
  }

  func testNetworkRankingHandlesIdleMissingAndDuplicateRows() throws {
    let header = ",bytes_in,bytes_out,\n"
    XCTAssertNil(NetworkRanking.parse(header + "Example.1,5000,1000,", seconds: 1))
    XCTAssertNil(NetworkRanking.parse(header + header, seconds: 0))
    let empty = try XCTUnwrap(NetworkRanking.parse(header + header, seconds: 1))
    XCTAssertTrue(empty.download.isEmpty && empty.upload.isEmpty)
    let lines = (1...15).map { "App.\($0),100,\($0)," }.joined(separator: "\n")
    let sample = try XCTUnwrap(NetworkRanking.parse(header + header + lines + "\nApp.1,100,1,", seconds: 1))
    XCTAssertEqual(sample.download.map(\.id), Array(1...10))
    XCTAssertEqual(sample.upload.map(\.id), Array((6...15).reversed()))
  }

  func testDashboardCPUComponentsUseSameTickWindow() {
    let reading = SystemSampler.cpuReading([10, 20, 65, 5], [0, 0, 0, 0])
    XCTAssertEqual(reading?.value, 35)
    XCTAssertEqual(reading?.systemPercent, 20)
    XCTAssertNil(SystemSampler.cpuReading([1, 2, 3, 4], [1, 2, 3, 4]))
  }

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
  func testComfortableStatusImagesFitBothTransferRates() async {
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
      let fourDigits = [Metric.upload: Reading(value: 999.9), .download: Reading(value: 999.9)]
      var full = History()
      full.readings = fourDigits
      var compact = BarPreferences()
      compact.width = .compact
      let required = StatusController.image(pair, history: full, preferences: compact)
      XCTAssertGreaterThanOrEqual(small.size.width, required.size.width)
      XCTAssertLessThanOrEqual(small.size.width, 61)
      XCTAssertLessThan(image([.memory]).size.width, 72)
      history.readings[.download] = Reading(value: 123400)
      let large = image(pair)
      XCTAssertEqual(large.size.width, small.size.width)
      history.readings[.upload] = Reading(value: 123400)
      history.readings[.download] = Reading(value: 8)
      XCTAssertEqual(image(pair).size, large.size)
      XCTAssertEqual(large.size.height, 22)
      XCTAssertFalse(large.isTemplate)
      XCTAssertTrue(StatusController.image(pair, history: history, preferences: BarPreferences(style: .symbols)).isTemplate)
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
        } else if key.network {
          XCTAssertEqual(plain.size, compact.size)
          XCTAssertEqual(compact.size.width, 60)
        } else {
          let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
          let sample = Reading(value: key == .cost ? 0.123 : 18.5)
          for (image, label, offset) in [
            (plain, key.label(sample, gb: false), 0.0),
            (compact, key.iconValue(sample, gb: false), 18.0),
          ] {
            let required = (label as NSString).size(withAttributes: [.font: font]).width
            XCTAssertGreaterThanOrEqual(image.size.width - offset - 2, required)
          }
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
  func testStackedRatesAlignArrowsAndLetUnitsFollowNumbers() async throws {
    try await MainActor.run {
      _ = NSApplication.shared
      var h = History()
      for (up, down) in [(0.258, 123.0), (2, 222), (1, 99_900), (999.9, 1_500_000)] {
        h.readings = [.upload: Reading(value: up), .download: Reading(value: down)]
        for mode in MetricWidth.allCases {
          var p = BarPreferences()
          p.width = mode
          let image = StatusController.image([.upload, .download], history: h, preferences: p)
          let pixels = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
          let half = pixels.pixelsHigh / 2
          func ink(_ range: Range<Int>) -> [Int] {
            (0..<pixels.pixelsWide).filter { x in
              range.contains { y in (pixels.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2 }
            }
          }
          let top = ink(0..<half)
          let bottom = ink(half..<pixels.pixelsHigh)
          XCTAssertEqual(try XCTUnwrap(top.first), try XCTUnwrap(bottom.first), accuracy: 1)
          let topEnd = try XCTUnwrap(top.last)
          let bottomEnd = try XCTUnwrap(bottom.last)
          XCTAssertGreaterThan(abs(topEnd - bottomEnd), 2)
          XCTAssertGreaterThan(max(topEnd, bottomEnd), pixels.pixelsWide / 2)
          if up == 2 {
            // The first digit of "2 KB/s" and "222 KB/s" should start together.
            let scale = CGFloat(pixels.pixelsWide) / image.size.width
            let afterArrow = try XCTUnwrap(top.first) + Int(7 * scale)
            XCTAssertEqual(try XCTUnwrap(top.first { $0 >= afterArrow }),
              try XCTUnwrap(bottom.first { $0 >= afterArrow }), accuracy: 1)
          }
        }
      }
    }
  }

  func testStackedRatesUseFourCharactersAndKeepDetailPrecision() {
    XCTAssertEqual(Metric.speed(0.258), "258 B/s")
    XCTAssertEqual(Metric.speed(1), "1 KB/s")
    XCTAssertEqual(Metric.speed(123_400), "123.4 MB/s")
    XCTAssertEqual(Metric.speed(123_400, short: true), "123 MB/s")
    XCTAssertEqual(Metric.speed(999.9, short: true), "1000 KB/s")
    XCTAssertEqual(Metric.speed(99_900, short: true), "99.9 MB/s")
    XCTAssertEqual(Metric.speed(nil, short: true), "—")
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

  func testStatusMarginsWithoutShrinkingImages() async throws {
    try await MainActor.run {
      _ = NSApplication.shared
      let bar = NSStatusBar.system
      let item = bar.statusItem(withLength: NSStatusItem.variableLength)
      defer { bar.removeStatusItem(item) }
      let button = try XCTUnwrap(item.button)
      var history = History()
      history.readings[.cpu] = Reading(value: 100)
      let initial = StatusController.image([.cpu], history: history)
      StatusController.display(initial, on: button, mode: .comfortable)
      let margin = (button.bounds.width - initial.size.width) / 2
      let expected = min(5, max(0, margin - 3))
      XCTAssertEqual(initial.alignmentRect.minX, expected)
      for mode: MetricWidth in [.comfortable, .compact, .comfortable, .spacious, .comfortable] {
        var prefs = BarPreferences()
        prefs.width = mode
        for group: [Metric] in [[.upload, .download], [.cpu]] {
          let image = StatusController.image(group, history: history, preferences: prefs)
          let size = image.size
          StatusController.display(image, on: button, mode: mode)
          let inset: CGFloat
          switch mode {
          case .compact: inset = min(6, max(0, margin - 2))
          case .comfortable: inset = expected
          case .spacious: inset = 0
          }
          XCTAssertEqual(image.alignmentRect, NSRect(origin: .zero, size: size).insetBy(dx: inset, dy: 0))
          XCTAssertEqual(button.image?.size, size)
          XCTAssertEqual(item.length, NSStatusItem.variableLength)
        }
      }
    }
  }

  func testComfortableCentersPercentagesAndPowerWithFixedPrefixes() async throws {
    try await MainActor.run {
      _ = NSApplication.shared
      let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
      func verify(_ prefix: String, levels: [Int] = [5, 46, 100], image: (Int) -> NSImage) throws {
        let start: CGFloat = prefix.isEmpty ? 18 : (prefix as NSString).size(withAttributes: [.font: font]).width
        var firstPrefix: [Int]?
        for level in levels {
          let result = image(level)
          let pixels = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(result.tiffRepresentation)))
          let scale = CGFloat(pixels.pixelsWide) / result.size.width
          let ink = (0..<pixels.pixelsWide).filter { x in
            (0..<pixels.pixelsHigh).contains { y in
              (pixels.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2
            }
          }
          let left = ink.filter { $0 < Int(start * scale) }
          XCTAssertFalse(left.isEmpty)
          if let firstPrefix { XCTAssertEqual(left, firstPrefix) } else { firstPrefix = left }
          let digits = ink.dropFirst(left.count)
          let center = CGFloat(try XCTUnwrap(digits.first) + XCTUnwrap(digits.last) + 1) / (2 * scale)
          XCTAssertEqual(center, (start + result.size.width) / 2, accuracy: 1.5,
            "prefix=\(prefix), level=\(level)")
        }
      }
      try verify("", levels: [5, 18, 200, 999]) { watts in
        var h = History()
        h.readings[.power] = Reading(value: Double(watts) + 0.9)
        return StatusController.image([.power], history: h)
      }
      for icon in [true, false] {
        for key in [Metric.cpu, .gpu, .memory, .disk] {
          var prefs = BarPreferences(style: .symbols)
          prefs.setIcon(icon, for: key)
          try verify(icon ? "" : key.labelParts(nil, gb: false).prefix) { level in
            var h = History()
            h.readings[key] = Reading(value: Double(level))
            return StatusController.image([key], history: h, preferences: prefs)
          }
        }
        var device = BatteryDevice(id: "test", name: "无线鼠标")
        device.text = !icon
        try verify(icon ? "" : "无线鼠标 ") { level in
          StatusController.batteryImage(device, level: level, mode: .comfortable)
        }
      }
    }
  }

  func testComfortablePowerFitsThreeDigitsAndOneDecimal() async {
    await MainActor.run {
      _ = NSApplication.shared
      let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
      XCTAssertEqual(Metric.power.value(200.9), "200.9 W")
      let textWidth = ("200.9 W" as NSString).size(withAttributes: [.font: font]).width
      for icon in [true, false] {
        var prefs = BarPreferences()
        prefs.setIcon(icon, for: .power)
        var h = History()
        let width = StatusController.image([.power], history: h, preferences: prefs).size.width
        XCTAssertEqual(width, max(60, ceil(textWidth) + (icon ? 18 : 0)))
        for watts in [0.0, 18.5, 99.9, 100.0, 200.9, 999.9] {
          h.readings[.power] = Reading(value: watts)
          XCTAssertEqual(StatusController.image([.power], history: h, preferences: prefs).size.width, width)
        }
      }
    }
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
          let label = icon ? "100%" : key.label(Reading(value: 100), gb: false)
          let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
          let full = ceil((label as NSString).size(withAttributes: [.font: font]).width)
            + (icon ? 18 : 0)
          XCTAssertLessThan(width(.compact, 4), width(.compact, 45))
          XCTAssertLessThan(width(.compact, 45), width(.compact, 100))
          XCTAssertEqual(width(.compact, 100), full)
          for value in [0.0, 4, 45, 99, 100] {
            XCTAssertEqual(width(.comfortable, value), full)
            XCTAssertEqual(width(.spacious, value), full + 18)
          }
        }
      }
      p.gigabytes = true
      p.width = .comfortable
      let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
      let required = ("MEM: 16.2 GB" as NSString).size(withAttributes: [.font: font]).width
      XCTAssertGreaterThanOrEqual(
        StatusController.image([.memory], history: h, preferences: p).size.width, required + 2)
    }
  }

  func testCompactNeverExceedsComfortableWidth() async {
    await MainActor.run {
      _ = NSApplication.shared
      var prefs = BarPreferences()
      prefs.enabled = Set(Metric.allCases)
      for split in [true, false] {
        prefs.split = split
        for icons in [true, false] {
          for key in Metric.allCases { prefs.setIcon(icons, for: key) }
          for gb in [true, false] {
            prefs.gigabytes = gb
            prefs.width = .comfortable
            let limits = StatusController.images(history: History(), preferences: prefs)
            prefs.width = .compact
            for value in [0.0, 5, 45, 100, 200.9, 999.9, 123456, 12345678900] {
              var h = History()
              for key in Metric.allCases {
                h.readings[key] = Reading(value: value,
                  capacity: Capacity(bytes: value * 1e9, total: 1024e9))
              }
              let live = StatusController.images(history: h, preferences: prefs)
              for (image, limit) in zip(live, limits) {
                XCTAssertLessThanOrEqual(image.size.width, limit.size.width)
              }
            }
          }
        }
      }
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
  func testDashboardBorrowsTemperatureWithoutAddingMenuItems() {
    let gauges: Set<Metric> = [.cpu, .gpu, .memory, .disk]
    XCTAssertEqual(StatusController.gauges, gauges)
    XCTAssertEqual(StatusController.dashboardSupplement(for: []), gauges.union([.cpuTemp, .gpuTemp]))
    XCTAssertEqual(StatusController.dashboardSupplement(for: gauges), [.cpuTemp, .gpuTemp])
    XCTAssertEqual(StatusController.dashboardSupplement(for: gauges.union([.cpuTemp])), [.gpuTemp])
    XCTAssertEqual(StatusController.dashboardSupplement(for: gauges.union([.gpuTemp])), [.cpuTemp])
    XCTAssertTrue(StatusController.dashboardSupplement(for: gauges.union([.cpuTemp, .gpuTemp])).isEmpty)
  }
  func testProcessorTemperaturesUseRollingSensorHighs() throws {
    XCTAssertEqual(Metric.cpu.processorTemperature, .cpuTemp)
    XCTAssertEqual(Metric.gpu.processorTemperature, .gpuTemp)
    XCTAssertNil(Metric.memory.processorTemperature)
    var h = History()
    let enabled: Set<Metric> = [.cpuTemp, .gpuTemp]
    h.accept([.cpuTemp: try XCTUnwrap(Reading.temperature([40, 70])),
              .gpuTemp: try XCTUnwrap(Reading.temperature([30, 50]))], enabled: enabled, at: 0)
    h.accept([.cpuTemp: try XCTUnwrap(Reading.temperature([40, 50])),
              .gpuTemp: try XCTUnwrap(Reading.temperature([40, 44]))], enabled: enabled, at: 60)
    XCTAssertEqual(h.readings[.cpuTemp]?.value, 45)
    XCTAssertEqual(h.average(.cpuTemp), 50)
    XCTAssertEqual(h.hottest(.cpuTemp), 70)
    XCTAssertEqual(h.average(.gpuTemp), 41)
    XCTAssertEqual(h.hottest(.gpuTemp), 50)
    h.accept([:], enabled: enabled, at: 61)
    XCTAssertNil(h.readings[.cpuTemp])
    XCTAssertEqual(h.average(.cpuTemp), 45)
    XCTAssertEqual(h.hottest(.cpuTemp), 50)
    XCTAssertEqual(h.hottest(.gpuTemp), 44)
    h.accept([:], enabled: [.gpuTemp], at: 62)
    XCTAssertNil(h.hottest(.cpuTemp))
    h.accept([:], enabled: [.gpuTemp], at: 121)
    XCTAssertNil(h.hottest(.gpuTemp))
    XCTAssertNil(h.average(.gpuTemp))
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

extension MetricTests {
  func testInheritedNetworkPipeDoesNotDelayTimeout() async {
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/bin/sh")
    child.arguments = ["-c", "/bin/sleep 3 & wait"]
    let start = ProcessInfo.processInfo.systemUptime
    let data = await NetworkRanking.read(child, timeout: 0.12)
    XCTAssertNil(data)
    XCTAssertFalse(child.isRunning)
    XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 1.5)
  }

  func testUnrelatedLocalhostTrafficDoesNotMaskAnIncompleteSample() throws {
    let header = ",interface,bytes_in,bytes_out,\n"
    let incomplete = header + header + "App.42,,125000,1100,\n"
    let local = "Local.43,,2400,100,\ntcp4 127.0.0.1:5000<->127.0.0.1:5001,lo0,2400,100,\n"
    XCTAssertNil(NetworkRanking.parse(incomplete + local, seconds: 1, proxyPorts: [1082]))
    let complete = incomplete + "tcp4 192.0.2.2:3222<->192.0.2.3:443,en0,125000,1100,\n"
    let sample = try XCTUnwrap(NetworkRanking.parse(complete + local + "Gone.44,,8,0,\n", seconds: 1))
    XCTAssertEqual(sample.download.map(\.id), [42])
    XCTAssertEqual(sample.upload.map(\.id), [42])
  }

  func testOnlyNonzeroSummaryWithoutDetailsFallsBack() async throws {
    let header = ",interface,bytes_in,bytes_out,\n"
    let totals = header + header + "App.42,,125000,1100,\n"
    var calls = 0
    let sample = await NetworkRanking.sample(seconds: 2, ports: [1082]) { seconds, ports in
      calls += 1
      if !ports.isEmpty { return NetworkRanking.parse(totals, seconds: seconds, proxyPorts: ports) }
      let summary = ",bytes_in,bytes_out,\n"
      return NetworkRanking.parse(summary + summary + "App.42,125000,1100,", seconds: seconds)
    }
    XCTAssertEqual(calls, 2)
    XCTAssertEqual(sample?.externalOnly, true)
    XCTAssertEqual(sample?.download.first?.value, 125)
    XCTAssertEqual(sample?.upload.first?.value, 1.1)
    let socket = "tcp4 127.0.0.1:5000<->127.0.0.1:5001,"
    XCTAssertNil(NetworkRanking.parse(totals + socket + ",125000,1100,", seconds: 1))
    XCTAssertNil(NetworkRanking.parse(totals + socket + "en0,,,", seconds: 1))
    let local = try XCTUnwrap(NetworkRanking.parse(totals + socket + "lo0,125000,1100,", seconds: 1))
    XCTAssertTrue(local.download.isEmpty && local.upload.isEmpty)
    XCTAssertNotNil(NetworkRanking.parse(header + header + "App.42,,0,0,", seconds: 1))
  }
}

extension MetricTests {
  func testSensorDiscoveryRecoversFromOpenReadAndPartialEnumeration() {
    var opens = 0, counts = 0, powerInfo = 0
    #if arch(arm64)
      let cpu: UInt32 = 0x5470_3031, gpu: UInt32 = 0x5467_3031 // Tp01, Tg01
    #else
      let cpu: UInt32 = 0x5443_3044, gpu: UInt32 = 0x5447_3044 // TC0D, TG0D
    #endif
    let sampler = SystemSampler {
      opens += 1
      if opens < 2 { return nil }
      return SMCReader { op, key, index, _ in
        var response = [UInt32](repeating: 0, count: 20)
        switch op {
        case .read where key == 0x234b_4559:
          counts += 1
          if counts == 1 { return nil }
          response[12] = UInt32(2).bigEndian
        case .index:
          if index == 1 && counts == 2 { return nil }
          response[0] = index == 0 ? cpu : gpu
        case .info:
          if key == 0x5053_5452 {
            powerInfo += 1
            if powerInfo == 1 { return nil }
          }
          response[7] = 4
          response[8] = 0x666c_7420
        case .read:
          response[12] = Float(key == cpu ? 45 : key == gpu ? 53 : 36).bitPattern
        }
        return response
      }
    }
    let metrics: Set<Metric> = [.power, .cpuTemp, .gpuTemp]
    for time in 0...9 { XCTAssertTrue(sampler.sample(metrics, at: Double(time)).isEmpty) }
    XCTAssertEqual(opens, 2)
    XCTAssertEqual(counts, 1)
    XCTAssertEqual(powerInfo, 1)
    let partial = sampler.sample(metrics, at: 10)
    XCTAssertEqual(partial[.cpuTemp]?.value, 45)
    XCTAssertNil(partial[.gpuTemp])
    XCTAssertEqual(partial[.power]?.value, 36)
    XCTAssertEqual(sampler.sample(metrics, at: 19)[.cpuTemp]?.value, 45)
    XCTAssertEqual(counts, 2)
    XCTAssertEqual(sampler.sample(metrics, at: 20)[.gpuTemp]?.value, 53)
    XCTAssertEqual(sampler.sample(metrics, at: 99)[.cpuTemp]?.value, 45)
    XCTAssertEqual(counts, 3)
    XCTAssertEqual(powerInfo, 2)
  }

  func testRepeatedSensorFailureBacksOffAndNewSessionRetriesImmediately() {
    var attempts = 0
    let sampler = SystemSampler { attempts += 1; return nil }
    for time in 0...600 { _ = sampler.sample([.cpuTemp], at: Double(time)) }
    XCTAssertEqual(attempts, 7) // 0, 5, 15, 35, 75, 155, 315
    _ = sampler.sample([], at: 601)
    _ = sampler.sample([.power], at: 602)
    XCTAssertEqual(attempts, 8)
  }
}
