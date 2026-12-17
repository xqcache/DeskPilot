import AppKit
import SwiftUI
import XCTest

@testable import DeskPilot

final class PermissionDragTests: XCTestCase {
  func testDragOffersOriginalAppFileURL() throws {
    let path = URL(fileURLWithPath: "/tmp/应用 构建/DeskPilot.app", isDirectory: true)
    let app = try XCTUnwrap(PermissionApp(path))
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    XCTAssertTrue(board.writeObjects([app.writer]))
    XCTAssertTrue(board.types?.contains(.fileURL) == true)
    let result = try XCTUnwrap(NSURL(from: board))
    XCTAssertEqual(result.path, path.path)
  }

  func testRejectsExecutableAndNonFileURLs() {
    XCTAssertNil(PermissionApp(URL(fileURLWithPath: "/tmp/DeskPilot.app/Contents/MacOS/DeskPilot")))
    XCTAssertNil(PermissionApp(URL(string: "https://example.com/DeskPilot.app")!))
  }

  func testPanelAndCardReceiveFileDrags() async throws {
    try await MainActor.run {
      _ = NSApplication.shared
      let app = try XCTUnwrap(PermissionApp(URL(fileURLWithPath: "/tmp/DeskPilot.app")))
      let panel = PermissionPanel().makePanel(app)
      XCTAssertFalse(panel.canBecomeKey)
      XCTAssertFalse(panel.canBecomeMain)
      XCTAssertTrue(panel.becomesKeyOnlyIfNeeded)
      XCTAssertFalse(panel.hidesOnDeactivate)
      XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
      XCTAssertEqual(panel.level, .floating)
      var dismissedByCard = false
      let card = NSHostingView(
        rootView: PermissionCard(app: app, dismissPanel: { dismissedByCard = true }, float: {}))
      let main = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 640, height: 185), styleMask: [.titled],
        backing: .buffered, defer: false)
      main.contentView = card
      for view in [try XCTUnwrap(panel.contentView), card] {
        view.layoutSubtreeIfNeeded()
        // AppKit must receive the initial drag, even while System Settings is active.
        @MainActor func findSource(_ v: NSView) -> NSView? {
          if v is FileDragView { return v }
          for child in v.subviews { if let source = findSource(child) { return source } }
          return nil
        }
        let source = try XCTUnwrap(findSource(view))
        XCTAssertGreaterThanOrEqual(source.bounds.width, 190)
        XCTAssertGreaterThanOrEqual(source.bounds.height, 70)
        XCTAssertTrue(source.acceptsFirstMouse(for: nil))
        XCTAssertFalse(source.needsPanelToBecomeKey)
        XCTAssertFalse(source.acceptsFirstResponder)
        let point = source.convert(NSPoint(x: 30, y: 35), to: view.superview)
        XCTAssertTrue(view.hitTest(point) === source, String(describing: view.hitTest(point)))
        let drag = try XCTUnwrap(source as? FileDragView)
        if view === card {
          drag.finishDrag()
          XCTAssertTrue(dismissedByCard)
        } else {
          panel.setFrameOrigin(NSPoint(x: -100000, y: -100000))
          panel.orderFront(nil)
          defer { panel.orderOut(nil) }
          XCTAssertTrue(panel.isVisible)
          XCTAssertFalse(panel.isKeyWindow)
          drag.finishDrag()
          XCTAssertFalse(panel.isVisible)
        }
      }
    }
  }
}
