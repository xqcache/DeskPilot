import AppKit
import Metal
import SwiftUI
import XCTest
@testable import DeskPilot

final class QuickWindowSmokeTests: XCTestCase {
  @MainActor
  func testDashboardOnlyReadings() async throws {
    guard ProcessInfo.processInfo.environment["DESKPILOT_WINDOW_TEST"] == "1" else {
      throw XCTSkip("Requires an interactive macOS menu bar")
    }
    let feed = StatusController()
    defer { feed.stop() }
    feed.setDashboardVisible(true)
    for _ in 0..<60 {
      if feed.dashboardHistory.readings[.disk] != nil { break }
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertNotNil(feed.dashboardHistory.readings[.disk])
    // Some Macs and virtual machines do not expose both sensor groups.
    if let sensors = SMCReader() {
      for key in [Metric.cpuTemp, .gpuTemp] where !sensors.temperatures(gpu: key == .gpuTemp).isEmpty {
        let reading = try XCTUnwrap(feed.dashboardHistory.readings[key])
        let hottest = try XCTUnwrap(reading.hottest)
        XCTAssertGreaterThanOrEqual(hottest, reading.value)
      }
    }
    XCTAssertTrue(feed.history.readings.isEmpty)
    feed.setDashboardVisible(false)
    XCTAssertTrue(feed.dashboardHistory.readings.isEmpty)
  }

  @MainActor
  private func verifyLamp() throws {
    let path = try XCTUnwrap(ProcessInfo.processInfo.environment["DESKPILOT_TEST_APP"],
      "Run the CMake check target so the window test uses the built DeskPilot.app")
    let url = try XCTUnwrap(DashboardLamp.libraryURL, "Missing Dashboard.metallib")
    XCTAssertEqual(url.standardizedFileURL.path,
      URL(fileURLWithPath: path).appendingPathComponent("Contents/Resources/Dashboard.metallib").standardizedFileURL.path)
    let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
    let library = try device.makeLibrary(URL: url)
    XCTAssertTrue(library.functionNames.contains("dashboardLamp"))
  }

  @MainActor
  func testDashboardLampContours() throws {
    guard ProcessInfo.processInfo.environment["DESKPILOT_WINDOW_TEST"] == "1" else {
      throw XCTSkip("Requires an interactive Mac with Metal")
    }
    _ = NSApplication.shared
    try verifyLamp()
    for detail in [false, true] {
      let w = detail ? 355 : 388, h = detail ? 700 : 620
      let origin = detail ? CGPoint(x: 355, y: 100) : CGPoint(x: 194, y: 0)
      let view = Color.blue.frame(width: CGFloat(w), height: CGFloat(h))
        .modifier(DashboardLamp(progress: 0.5, origin: origin, detail: detail))
      let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(ImageRenderer(content: view).cgImage))
      // Measure from the icon downwards, or from the right edge towards the left.
      let span = detail ? h : w
      let lengths = [0.01, 0.12, 0.40, 0.52, 0.9].map { fraction -> Int in
        var count = 0
        for i in 0..<span {
          let x = detail ? w - 1 - Int(fraction * Double(w)) : i
          let y = detail ? i : Int(fraction * Double(h))
          if (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 { count += 1 }
        }
        return count
      }
      print("Magic Lamp midpoint", detail ? "detail" : "main", lengths)
      XCTAssertTrue((5...40).contains(lengths[0]))
      XCTAssertGreaterThan(lengths[1], lengths[0])
      XCTAssertGreaterThan(lengths[2], span / 2)
      XCTAssertGreaterThan(lengths[3], lengths[2])
      XCTAssertEqual(lengths[4], 0)
    }
  }

  @MainActor
  func testLiveNetworkCardSamplesBothDirectionsAfterReopening() async throws {
    guard ProcessInfo.processInfo.environment["DESKPILOT_WINDOW_TEST"] == "1" else {
      throw XCTSkip("Requires an interactive Mac with nettop")
    }
    _ = NSApplication.shared
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 325, height: 260),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.alphaValue = 0
    defer { panel.orderOut(nil) }
    for metric in [Metric.download, .upload] {
      let recent = RecentRanking<NetworkRanking>()
      panel.contentView = NSHostingView(rootView: ProcessRanking(metric: metric, interval: 2,
        recent: recent, recentGPU: RecentRanking()))
      panel.orderFrontRegardless()
      for _ in 0..<60 {
        if recent.latest() != nil { break }
        try await Task.sleep(for: .milliseconds(100))
      }
      // An idle Mac can legitimately have no rows. A nil sample means the view
      // never received the counters. Log counts only, never process details.
      let result = try XCTUnwrap(recent.latest())
      print("Live network card", metric, "rows", result.download.count, result.upload.count)
      panel.orderOut(nil)
      panel.contentView = nil
    }
  }

  @MainActor
  func testMetricPickersInDashboardLayer() throws {
    guard ProcessInfo.processInfo.environment["DESKPILOT_WINDOW_TEST"] == "1" else {
      throw XCTSkip("Requires an interactive Mac with Metal")
    }
    _ = NSApplication.shared
    try verifyLamp()
    for scheme in [ColorScheme.light, .dark] {
      for active in [Metric.download, .upload, .cpu, .cpuTemp, .gpu, .gpuTemp] {
        let options: [Metric] = active.network ? [.download, .upload]
          : active == .cpu || active == .cpuTemp ? [.cpu, .cpuTemp] : [.gpu, .gpuTemp]
        let content = DashboardMetricPicker(options: options, active: active) { _ in }
          .frame(width: 160, height: 60)
          .background(scheme == .light ? Color.white : Color.black)
          .modifier(DashboardLamp(progress: 1, origin: CGPoint(x: 160, y: 30), detail: true))
          .environment(\.colorScheme, scheme)
        let image = try XCTUnwrap(ImageRenderer(content: content).cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)
        // Native controls inside a layerEffect may render as a yellow warning rectangle.
        var yellow = 0
        var ink = [0, 0]
        for x in 24..<136 {
          for y in 19..<41 {
            guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            if c.redComponent > 0.8 && c.greenComponent > 0.6 && c.blueComponent < 0.25 { yellow += 1 }
            if scheme == .light ? c.redComponent < 0.65 : c.redComponent > 0.35 {
              ink[x < 80 ? 0 : 1] += 1
            }
          }
        }
        XCTAssertEqual(yellow, 0)
        XCTAssertTrue(ink.allSatisfy { $0 > 10 }, "Both options must have visible labels for \(active): \(ink)")
      }
    }
  }

  // Inspect the actual two-column host with demo data, never the desktop.
  @MainActor
  private func checkAppearance(_ panel: NSWindow, model: Model) async throws {
    let host = try XCTUnwrap(panel.contentView)
    func brightness(_ theme: String, expected: NSAppearance.Name) async throws -> [CGFloat] {
      // Exercise the same preference as General, not a forced window appearance.
      model.prefs.theme = theme
      try await Task.sleep(for: .milliseconds(350))
      XCTAssertEqual(panel.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]), expected)
      host.layoutSubtreeIfNeeded()
      let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: image)
      return [0, image.pixelsWide / 2].map { start in
        var samples = [CGFloat]()
        for x in stride(from: start + 40, to: start + image.pixelsWide / 2 - 40, by: 12) {
          for y in stride(from: 30, to: image.pixelsHigh / 2, by: 12) {
            if let c = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.2 {
              samples.append(c.greenComponent)
            }
          }
        }
        return samples.isEmpty ? 0 : samples.sorted()[samples.count / 2]
      }
    }
    let light = try await brightness("浅色", expected: .aqua)
    let dark = try await brightness("深色", expected: .darkAqua)
    print("Dashboard glass light", light, "dark", dark)
    for side in 0..<2 {
      XCTAssertGreaterThan(light[side], dark[side] + 0.25, "Both cards must track General → Appearance")
    }
  }

  @MainActor
  func testMenuWindow() async throws {
    guard ProcessInfo.processInfo.environment["DESKPILOT_WINDOW_TEST"] == "1" else {
      throw XCTSkip("Requires an interactive macOS menu bar")
    }
    try verifyLamp()
    let app = NSApplication.shared
    let original = app.appearance
    defer { app.appearance = original }
    let item = NSStatusBar.system.statusItem(withLength: 30)
    defer { NSStatusBar.system.removeStatusItem(item) }
    let button = try XCTUnwrap(item.button)
    button.title = "D"
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = Model(smoke: true, previewDirectory: directory)
    model.barPrefs.enabled = Set(Metric.allCases)
    model.statusController.preview(.example)
    let menu = QuickWindow()
    defer { menu.close() }
    for group: [Metric] in [[], [.memory], [.cpu], [.upload, .download], [.upload], [.download]] {
      let theme = group.isEmpty ? "跟随系统" : group == [.memory] ? "深色" : group == [.cpu] ? "浅色" : "跟随系统"
      model.prefs.theme = theme
      menu.toggle(button, model: model, group: group)
      let firstFrame = try XCTUnwrap(app.windows.first {
        $0.isVisible && $0.level == .popUpMenu && $0 is NSPanel
      }).frame
      // Wait through the full entrance, including the staged side card.
      try await Task.sleep(for: .milliseconds(group.isEmpty ? 560 : 760))
      let panel = try XCTUnwrap(app.windows.first { $0.isVisible && $0.level == .popUpMenu && $0 is NSPanel })
      let expected: NSAppearance.Name? = theme == "深色" ? .darkAqua : theme == "浅色" ? .aqua : nil
      XCTAssertEqual(app.appearance?.name, expected)
      XCTAssertNil(panel.appearance, "Dashboard should inherit the app theme")
      XCTAssertEqual(panel.effectiveAppearance.name, app.effectiveAppearance.name)
      let visible = try XCTUnwrap(panel.screen).visibleFrame
      print("Dashboard frame", panel.frame, "visible", visible)
      XCTAssertEqual(firstFrame, panel.frame, "Dashboard must have its final size before it becomes visible")
      XCTAssertEqual(panel.alphaValue, 1, accuracy: 0.01)
      XCTAssertTrue(visible.contains(panel.frame))
      XCTAssertEqual(panel.frame.width, visible.width >= 773 ? 753 : group.isEmpty ? 388 : 355)
      XCTAssertGreaterThan(panel.frame.height, 250)
      if group.isEmpty && visible.width >= 773 {
        menu.toggle(button, model: model, group: [.cpu])
        try await Task.sleep(for: .milliseconds(560))
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(panel.frame.width, 753)
        let cpuFrame = panel.frame
        try await checkAppearance(panel, model: model)
        XCTAssertEqual(panel.frame, cpuFrame)
        let selection = try XCTUnwrap(menu.selection)
        // Exercise the real host resizing, not just the arithmetic in QuickPlacement.
        model.remotePrefs.enabled = true
        model.barPrefs.devices = (1...4).map { BatteryDevice(id: "test-\($0)", name: "设备 \($0)") }
        selection.extras = true
        try await Task.sleep(for: .milliseconds(420))
        XCTAssertEqual(panel.frame.maxY, cpuFrame.maxY)
        XCTAssertTrue(visible.contains(panel.frame))
        if visible.height > 950 { XCTAssertGreaterThan(panel.frame.height, 800) }
        selection.editingModules = true
        try await Task.sleep(for: .milliseconds(240))
        XCTAssertEqual(panel.frame.maxY, cpuFrame.maxY)
        XCTAssertTrue(visible.contains(panel.frame))
        XCTAssertEqual(selection.group, [.cpu])
        selection.editingModules = false
        selection.extras = false
        model.barPrefs.devices = []
        model.remotePrefs.enabled = false
        try await Task.sleep(for: .milliseconds(420))
        XCTAssertEqual(panel.frame, cpuFrame)
        for _ in 0..<3 {
          selection.select([])
          try await Task.sleep(for: .milliseconds(550))
          XCTAssertTrue(selection.group.isEmpty)
          XCTAssertEqual(panel.frame, cpuFrame)
          selection.select([.cpu])
          try await Task.sleep(for: .milliseconds(550))
          XCTAssertEqual(selection.group, [.cpu])
          XCTAssertEqual(panel.frame, cpuFrame)
          XCTAssertTrue(panel.isVisible)
        }
        for key: Metric in [.gpu, .memory, .disk, .cpu, .disk, .cpu] {
          menu.toggle(button, model: model, group: [key])
          try await Task.sleep(for: .milliseconds(300))
          XCTAssertEqual(panel.frame.maxX, cpuFrame.maxX)
          XCTAssertEqual(panel.frame.maxY, cpuFrame.maxY)
          XCTAssertTrue(panel.isVisible)
          XCTAssertTrue(visible.contains(panel.frame))
          XCTAssertEqual(panel.frame, cpuFrame, "Gauge changes must not resize the host")
        }
      }
      try await Task.sleep(for: .milliseconds(350))
      menu.dismiss()
      menu.dismiss()
      XCTAssertTrue(panel.isVisible)
      // Allow scheduling slack above the 384 ms main animation, but
      // catch the old sequential 360 + 384 ms dismissal.
      try await Task.sleep(for: .milliseconds(600))
      XCTAssertFalse(panel.isVisible)
    }
    menu.toggle(button, model: model, group: [.cpu])
    menu.dismiss()
    menu.toggle(button, model: model, group: [])
    try await Task.sleep(for: .milliseconds(850))
    XCTAssertTrue(app.windows.contains {
      $0.isVisible && $0.level == .popUpMenu && $0 is NSPanel && $0.frame.width == (($0.screen?.visibleFrame.width ?? 0) >= 773 ? 753 : 388)
    })
  }
}
