import SwiftUI
import AppKit
import XCTest
@testable import DeskPilot

final class QuickPlacementTests: XCTestCase {
  @MainActor
  func testDashboardTracksSettingsButNotFloatingPanels() throws {
    let model = Model(smoke: true, previewDirectory: FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString))
    let ownID = "local.xqliang.DeskPilot"
    var other = TargetApp("com.openai.chat")
    other.pid = getpid() + 1
    model.front = other
    model.apps = [other]
    let own = try XCTUnwrap(model.appsIncludingSelf(currentID: ownID).first { $0.pid == getpid() })
    XCTAssertEqual(own.id, ownID)
    let bounds = CGRect(x: 10, y: 20, width: 900, height: 600)
    let settings = AppResolver.WindowCandidate(pid: getpid(), layer: 0, number: 42, bounds: bounds)
    let panel = AppResolver.WindowCandidate(pid: getpid(), layer: 101, number: 43, bounds: bounds)
    let chat = AppResolver.WindowCandidate(pid: getpid() + 1, layer: 0, number: 46, bounds: bounds)
    let accessory = AppResolver.WindowCandidate(pid: getpid() + 2, layer: 0, number: 50, bounds: bounds)
    let helper = AppResolver.WindowCandidate(pid: getpid(), layer: 0, number: 44,
                                              bounds: CGRect(x: 0, y: 0, width: 66, height: 20))
    model.captureDashboardFront(settingsNumber: 42, settingsActive: true, windows: {
      XCTFail("No window enumeration is needed when settings is active")
      return []
    }, currentID: ownID)
    XCTAssertEqual(model.dashboardTarget, own)
    XCTAssertEqual(model.front, other)
    model.captureDashboardFront(settingsNumber: 42, settingsActive: false,
                                windows: { [panel, accessory, helper, settings, chat] }, currentID: ownID)
    XCTAssertEqual(model.dashboardFront, own)
    model.selected = other
    XCTAssertEqual(model.dashboardTarget, other)
    model.selected = nil
    XCTAssertEqual(model.dashboardTarget, own)
    model.captureDashboardFront(settingsNumber: 42, settingsActive: false,
                                windows: { [panel, helper, chat, settings] }, currentID: ownID)
    XCTAssertEqual(model.dashboardTarget, other)
    model.captureDashboardFront(settingsNumber: 42, settingsActive: false, source: .settings,
                                windows: { [chat, settings] }, currentID: ownID)
    XCTAssertEqual(model.dashboardTarget, own)
    model.captureDashboardFront(settingsNumber: 42, settingsActive: false, source: .shortcut,
                                windows: { [chat, settings] }, currentID: ownID)
    XCTAssertEqual(model.dashboardTarget, other)
    model.selected = own
    model.captureDashboardFront(settingsNumber: nil, settingsActive: false, windows: {
      XCTFail("Closed or minimized settings must not trigger window enumeration")
      return []
    }, currentID: ownID)
    XCTAssertEqual(model.dashboardTarget, own)
    model.selected = nil
    XCTAssertEqual(model.dashboardTarget, other)
  }

  func testQuickLayoutStartsWithPinAndAllowsMovingTheDivider() {
    let initial = QuickLayout()
    XCTAssertEqual(initial.visible(expanded: false, display: true, remote: true),
                   [.pin, .bluetooth, .display, .more])
    let compact = initial.moving(.more, by: -2)
    XCTAssertEqual(compact.visible(expanded: false, display: true, remote: true), [.pin, .more])
    XCTAssertEqual(compact.visible(expanded: true, display: true, remote: true),
                   [.pin, .more, .bluetooth, .display, .mouse, .remote])
    XCTAssertEqual(initial.moving(.more, by: -10).visible(expanded: false, display: true, remote: true), [.more])
  }

  func testQuickLayoutPreservesInactiveModulesAndUserOrder() {
    let changed = QuickLayout().moving(.remote, by: -8).moving(.bluetooth, by: 10)
    let restored = QuickLayout(changed.storage)
    XCTAssertEqual(restored, changed)
    XCTAssertEqual(restored.visible(expanded: false, display: false, remote: false), [.pin, .more])
    XCTAssertEqual(restored.visible(expanded: false, display: true, remote: true),
                   [.remote, .pin, .display, .more])
    XCTAssertEqual(restored.visible(expanded: true, display: false, remote: false),
                   [.pin, .more, .mouse, .bluetooth])
  }

  func testQuickLayoutRepairsMissingAndDuplicateItems() {
    let repaired = QuickLayout("mouse,pin,older,mouse,more,more")
    XCTAssertEqual(repaired.order, [.mouse, .pin, .more, .bluetooth, .display, .remote])
    XCTAssertEqual(QuickLayout("unknown"), QuickLayout())
    XCTAssertEqual(QuickLayout(repaired.storage), repaired)
    for item in QuickModule.allCases {
      for step in -6...6 {
        let moved = repaired.moving(item, by: step)
        XCTAssertEqual(Set(moved.order), Set(QuickModule.allCases))
        XCTAssertEqual(moved.order.count, QuickModule.allCases.count)
      }
    }
  }

  func testSliderTracksKnobAndClampsDraggingBeyondEdges() {
    for width: CGFloat in [80, 174, 240] {
      for minimum: Double in [0, 15] {
        XCTAssertEqual(DashboardSlider.level(at: -10, width: width, minimum: minimum), minimum)
        XCTAssertEqual(DashboardSlider.level(at: 7, width: width, minimum: minimum), minimum)
        XCTAssertEqual(DashboardSlider.level(at: width / 2, width: width, minimum: minimum),
                       ((100 + minimum) / 2).rounded())
        XCTAssertEqual(DashboardSlider.level(at: width - 7, width: width, minimum: minimum), 100)
        XCTAssertEqual(DashboardSlider.level(at: width + 20, width: width, minimum: minimum), 100)
      }
    }
  }

  func testReverseTiming() {
    for detail in [true, false] {
      let opening = DashboardTiming.duration(detail: detail, closing: false)
      let closing = DashboardTiming.duration(detail: detail, closing: true)
      XCTAssertEqual(opening / closing, 1.25, accuracy: 0.0001)
    }
  }

  func testMetricStripMovesOnePageInEitherDirection() {
    let width = MetricStrip.width
    for direction: CGFloat in [-1, 1] {
      let initial = MetricStrip.offset(direction: direction, progress: 0)
      XCTAssertEqual(initial, direction > 0 ? 0 : -width)
      for step in 1...100 {
        let progress = CGFloat(step) / 100
        let x = MetricStrip.offset(direction: direction, progress: progress)
        XCTAssertEqual(x, initial - direction * progress * width, accuracy: 0.001)
        XCTAssertTrue((-width...0).contains(x))
      }
    }
  }

  func testGaugeNavigation() {
    let order: [Metric] = [.cpu, .gpu, .memory, .disk]
    for (i, from) in order.enumerated() {
      for (j, to) in order.enumerated() {
        XCTAssertEqual(DashboardSelection.direction(from: [from], to: [to]), CGFloat((j - i).signum()))
      }
    }
    XCTAssertEqual(DashboardSelection.direction(from: [], to: [.cpu]), 0)
    XCTAssertEqual(DashboardSelection.direction(from: [.power], to: [.disk]), 0)
  }

  func testUnfoldAnchorsAndDirection() {
    let size = CGSize(width: 355, height: 600)
    for detail in [true, false] {
      let origin = detail ? CGPoint(x: size.width, y: 98) : CGPoint(x: 270, y: 0)
      var previous: CGFloat = 0
      for step in 0...10 {
        let effect = DashboardUnfold(progress: CGFloat(step) / 10, origin: origin, detail: detail)
        let transform = effect.effectValue(size: size)
        let anchor = origin.applying(transform)
        XCTAssertEqual(anchor.x, origin.x, accuracy: 0.01)
        XCTAssertEqual(anchor.y, origin.y, accuracy: 0.01)
        let end = CGPoint(x: 0, y: size.height).applying(transform)
        let extent = detail ? size.width - end.x : end.y
        XCTAssertGreaterThan(extent, previous)
        previous = extent
        if step == 10 { XCTAssertTrue(transform.isIdentity) }
      }
    }
  }

  func testEntranceFollowsClickWhenClamped() {
    let layout = QuickPlacement(visible: CGRect(x: 0, y: 74, width: 1680, height: 945),
      button: CGRect(x: 1600, y: 1019, width: 36, height: 24))
    for details in [true, false] {
      XCTAssertEqual(layout.entranceX(click: 1630, showingDetails: details), 348)
    }
  }

  func testColumnsStayInsideClickedDisplay() {
    let screens = [
      CGRect(x: 0, y: 74, width: 1680, height: 945),
      CGRect(x: -1280, y: -400, width: 1280, height: 680),
      CGRect(x: 0, y: 1080, width: 800, height: 575),
      CGRect(x: 1440, y: 25, width: 640, height: 490),
    ]
    for screen in screens {
      for x in [screen.minX, screen.midX, screen.maxX - 26] {
        let button = CGRect(x: x, y: screen.maxY, width: 26, height: 24)
        let layout = QuickPlacement(visible: screen, button: button)
        for size in [CGSize(width: 388, height: 630), CGSize(width: 753, height: 712),
                     CGSize(width: 355, height: 920)] {
          let frame = layout.frame(size)
          XCTAssertTrue(screen.insetBy(dx: 10, dy: 10).contains(frame))
          XCTAssertEqual(frame.maxY, screen.maxY - 10)
          XCTAssertEqual(frame.width, min(size.width, screen.width - 20))
        }
      }
    }
  }

  func testOpeningDetailsPreservesControlPositionNearRightEdge() {
    let layout = QuickPlacement(visible: CGRect(x: 0, y: 74, width: 1680, height: 945),
      button: CGRect(x: 1600, y: 1019, width: 36, height: 24))
    let controls = layout.frame(CGSize(width: 388, height: 630))
    let expanded = layout.frame(CGSize(width: 753, height: 712))
    XCTAssertEqual(controls.maxX, 1670)
    XCTAssertEqual(expanded.maxX, controls.maxX)
    XCTAssertEqual(expanded.maxY, controls.maxY)
    XCTAssertEqual(controls.minX - expanded.minX, 365)
  }
}
