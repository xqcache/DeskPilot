import AppKit
import XCTest

@testable import DeskPilot

final class WindowPickerTests: XCTestCase {
  let point = CGPoint(x: 140, y: 800)
  func row(
    _ number: Int, _ pid: pid_t = 999999, layer: Int = 0,
    box: CGRect = CGRect(x: 60, y: 100, width: 300, height: 250)
  ) -> [String: Any] {
    [
      kCGWindowNumber as String: number, kCGWindowOwnerPID as String: pid,
      kCGWindowLayer as String: layer, kCGWindowBounds as String: box.dictionaryRepresentation,
    ]
  }
  func testNativeHitSkipsTransparentLayersAndDoesNotFallThrough() {
    let rows = [row(20, layer: 20), row(10, getpid()), row(1), row(2)]
    func target(_ id: CGWindowID) -> PickTarget? {
      PickTarget.hit(point, in: rows, desktopTop: 1000, mirrors: [:], pinned: [1], hitID: id)
    }
    XCTAssertEqual(target(2)?.source, 2)
    XCTAssertEqual(target(2)?.unpin, false)
    XCTAssertEqual(target(1)?.unpin, true)
    XCTAssertNil(target(10))
    XCTAssertNil(target(20))
    XCTAssertNil(target(0))
  }
  func testClickThroughMirrorUnpinsOriginalOnlyWhenAboveHit() {
    let mirror = row(44, getpid(), layer: 3)
    func target(_ rows: [[String: Any]]) -> PickTarget? {
      PickTarget.hit(point, in: rows, desktopTop: 1000, mirrors: [44: 9], pinned: [9], hitID: 2)
    }
    XCTAssertEqual(target([mirror, row(2)])?.source, 9)
    XCTAssertEqual(target([mirror, row(2)])?.unpin, true)
    XCTAssertEqual(target([row(2), mirror])?.source, 2)
  }
  func testSecondaryDisplayWithNegativeOrigin() {
    let rect = CGRect(x: -1200, y: -200, width: 580, height: 380)
    let hit = PickTarget.hit(
      CGPoint(x: -985, y: 1031), in: [row(104, box: rect)], desktopTop: 900,
      mirrors: [:], pinned: [], hitID: 104)
    XCTAssertEqual(hit?.frame, CGRect(x: -1200, y: 720, width: 580, height: 380))
  }
  func testOnlyMatchingDownAndUpSelectOnce() {
    let picker = WindowPicker()
    let a = PickTarget(source: 1, pid: 2, frame: .zero, unpin: false)
    let b = PickTarget(source: 2, pid: 2, frame: .zero, unpin: true)
    var results = [PickTarget?]()
    picker.track({ $0.x > 10 ? a : b }) { results.append($0) }
    picker.hover(point)
    XCTAssertTrue(results.isEmpty)
    picker.press(point)
    picker.release(.zero)
    XCTAssertTrue(results.isEmpty)
    picker.press(.zero)
    picker.release(.zero)
    picker.cancel()
    XCTAssertEqual(results, [b])
    XCTAssertFalse(picker.active)
  }
  func testFocusAnimationKeepsSameTargetButNotDifferentProcessOrAction() {
    let target = PickTarget(source: 1, pid: 42, frame: .zero, unpin: false)
    let moved = PickTarget(
      source: 1, pid: 42, frame: CGRect(x: 0, y: 2, width: 250, height: 200), unpin: false)
    XCTAssertTrue(target.matches(moved))
    XCTAssertFalse(target.matches(PickTarget(source: 1, pid: 43, frame: .zero, unpin: false)))
    XCTAssertFalse(target.matches(PickTarget(source: 1, pid: 42, frame: .zero, unpin: true)))
  }
  func testEscapeAndRightClickNeverPin() async {
    await MainActor.run {
      _ = NSApplication.shared
      let picker = WindowPicker()
      let panel = PickPanel(
        contentRect: NSRect(x: -12000, y: -12000, width: 600, height: 350),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      panel.picker = picker
      let view = PickSurface(frame: .zero)
      view.picker = picker
      panel.contentView = view
      XCTAssertTrue(panel.canBecomeKey)
      XCTAssertTrue(view.acceptsFirstMouse(for: nil))
      var cancelled = 0
      for i in 0..<2 {
        picker.track({ _ in nil }) { result in
          XCTAssertNil(result)
          cancelled += 1
        }
        if i == 0 {
          panel.keyDown(
            with: NSEvent.keyEvent(
              with: .keyDown, location: .zero, modifierFlags: [],
              timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "\u{1b}",
              charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!)
        } else {
          view.rightMouseDown(
            with: NSEvent.mouseEvent(
              with: .rightMouseDown, location: .zero, modifierFlags: [],
              timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 1,
              clickCount: 1, pressure: 1)!)
        }
        XCTAssertFalse(picker.active)
      }
      XCTAssertEqual(cancelled, 2)
    }
  }
  func testRestoreOnlyCompleteDeskPilotArchives() throws {
    var backup = Archive(prefs: Preferences(), tree: MenuTree(), rules: Rule.defaults())
    func restore(_ archive: Archive) throws {
      try JSONDecoder().decode(Archive.self, from: JSONEncoder().encode(archive)).validate()
    }
    try restore(backup)
    backup.application = "AnotherApp"
    XCTAssertThrowsError(try restore(backup))
    backup.application = nil
    XCTAssertThrowsError(try restore(backup))
    backup.version = 1
    try restore(backup)
    let rulesOnly = try JSONEncoder().encode(Configuration(rules: Rule.defaults()))
    XCTAssertThrowsError(try JSONDecoder().decode(Archive.self, from: rulesOnly))
  }
}
