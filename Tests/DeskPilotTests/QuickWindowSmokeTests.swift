import AppKit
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
    XCTAssertTrue(feed.history.readings.isEmpty)
    feed.setDashboardVisible(false)
    XCTAssertTrue(feed.dashboardHistory.readings.isEmpty)
  }

  @MainActor
  func testMenuWindow() async throws {
    guard ProcessInfo.processInfo.environment["DESKPILOT_WINDOW_TEST"] == "1" else {
      throw XCTSkip("Requires an interactive macOS menu bar")
    }
    let app = NSApplication.shared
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
      menu.toggle(button, model: model, group: group)
      let firstFrame = try XCTUnwrap(app.windows.first {
        $0.isVisible && $0.level == .popUpMenu && $0 is NSPanel
      }).frame
      try await Task.sleep(for: .milliseconds(400))
      let panel = try XCTUnwrap(app.windows.first { $0.isVisible && $0.level == .popUpMenu && $0 is NSPanel })
      let visible = try XCTUnwrap(panel.screen).visibleFrame
      print("Dashboard frame", panel.frame, "visible", visible)
      XCTAssertEqual(firstFrame, panel.frame, "Dashboard must have its final size before it becomes visible")
      XCTAssertEqual(panel.alphaValue, 1, accuracy: 0.01)
      XCTAssertTrue(visible.contains(panel.frame))
      XCTAssertEqual(panel.frame.width, visible.width >= 773 ? 753 : group.isEmpty ? 388 : 355)
      XCTAssertGreaterThan(panel.frame.height, 250)
      if group.isEmpty && visible.width >= 773 {
        menu.toggle(button, model: model, group: [.cpu])
        try await Task.sleep(for: .milliseconds(260))
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(panel.frame.width, 753)
        let cpuFrame = panel.frame
        let selection = try XCTUnwrap(menu.selection)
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
