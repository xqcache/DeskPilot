import AppKit
import ScreenCaptureKit
import XCTest

@testable import DeskPilot

final class DesignTests: XCTestCase {
  func testPinFramesRemainInPointsAndReverseAcrossScreens() {
    for rect in [
      CGRect(x: 80, y: 65, width: 1237, height: 800),
      CGRect(x: -1620, y: -220, width: 1480, height: 980),
      CGRect(x: 31, y: 1720, width: 435, height: 302),
    ] {
      let actual = PinGeometry.appKit(rect, top: 1050)
      XCTAssertEqual(actual.size, rect.size)
      XCTAssertEqual(PinGeometry.appKit(actual, top: 1050), rect)
    }
  }
  func testParkOutsideAllDisplays() {
    let screens = [
      CGRect(x: -1680, y: -190, width: 1680, height: 1050),
      CGRect(x: 0, y: 0, width: 1920, height: 1080),
      CGRect(x: 1920, y: -100, width: 2304, height: 1540),
    ]
    let original = CGRect(x: 501, y: 240, width: 1220, height: 777)
    XCTAssertTrue(PinGeometry.overlaps(original, displays: screens))
    let target = CGRect(
      origin: PinGeometry.parkingPoint(for: original, displays: screens), size: original.size)
    XCTAssertFalse(PinGeometry.overlaps(target, displays: screens))
  }
  func testFullKeyNamesRemainSingleCaps() {
    XCTAssertEqual(Rule.defaults()[0].combo?.parts, ["⌃", "⌥", "⌘", "T"])
    XCTAssertEqual(Combo(122, Combo.cmd).parts, ["⌘", "F1"])
    XCTAssertEqual(Combo(49, Combo.ctrl).parts, ["⌃", "空格"])
  }
  func testCreditsMatchBundledSources() throws {
    let urls = ProjectLinks.repositories.map(\.absoluteString)
    XCTAssertEqual(
      urls,
      [
        "https://github.com/MonitorControl/MonitorControl",
        "https://github.com/alphaArgon/ScrollToZoom",
        "https://github.com/Caldis/Mos", "https://github.com/lihaoyun6/Topit",
        "https://github.com/HD838A/remote-mic-app",
      ])
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    let sources = try String(
      contentsOf: root.appending(path: "Resources/Notices/Sources.txt"), encoding: .utf8)
    XCTAssertEqual(
      sources.components(separatedBy: .newlines).filter { $0.hasPrefix("https://") }, urls)
    for name in ["KeyPilot", "FinderOpenHere", "MousePilot"] {
      XCTAssertFalse(sources.contains(name))
    }
  }
  func testArtworkResources() {
    for name in ["Flight", "Lake", "Dusk", "Auto", "Light", "Dark", "Day", "Night"] {
      XCTAssertGreaterThan(Art.image(name).size.width, 80, name)
    }
  }
  func testFinderRegistrationRequiresTheCurrentCopy() {
    let url = URL(fileURLWithPath: "/Applications/Desk Pilot.app/Contents/PlugIns/DeskFinder.appex")
    let id = FinderRegistration.identifier
    let listing = "+    \(id)(0.4.0)    \(url.path)"
    let current = FinderRegistration.parse(listing, expected: url)
    XCTAssertEqual(current, .current(true))
    XCTAssertTrue(current.enabled(system: false))
    let disabled = FinderRegistration.parse("-    \(id)(0.4.0)    \(url.path)", expected: url)
    XCTAssertFalse(disabled.enabled(system: true))
    let stale = FinderRegistration.parse(
      listing, expected: URL(fileURLWithPath: "/Other/DeskFinder.appex"))
    XCTAssertEqual(stale, .otherCopy)
    XCTAssertFalse(stale.enabled(system: true))
    XCTAssertEqual(FinderRegistration.parse("", expected: url), .missing)
    XCTAssertEqual(FinderRegistration.parse("nonstandard output", expected: url), .unknown)
    XCTAssertTrue(FinderRegistration.unknown.enabled(system: true))
  }
  func testFinderRegistrationRecovery() {
    let url = URL(fileURLWithPath: "/Applications/Desk Pilot.app/Contents/PlugIns/DeskFinder.appex")
    let missing = "  (no matches)\n"
    let current =
      "    \(FinderRegistration.identifier)(0.4.9)\tUUID\t2026-12-18 13:41:40 +0000\t\(url.path)\n (1 plug-in)\n"
    let other = current.replacingOccurrences(of: "/Applications/", with: "/Other/")
    func check(
      _ reports: [String?], _ expected: FinderRegistration, adds: Int = 0,
      manual: Bool = false, repair: Bool = true, file: StaticString = #filePath, line: UInt = #line
    ) {
      var queue = reports
      var added = 0
      let result = FinderRegistration.resolve(
        expected: url, register: manual, repairMissing: repair,
        run: { args in
          if args == ["-a", url.path] {
            added += 1
            return ""
          }
          XCTAssertEqual(args, ["-m", "-v", "-i", FinderRegistration.identifier])
          guard !queue.isEmpty else {
            XCTFail("Unexpected query")
            return nil
          }
          return queue.removeFirst()
        }, pause: {})
      XCTAssertEqual(result, expected, file: file, line: line)
      XCTAssertEqual(added, adds, file: file, line: line)
      XCTAssertTrue(queue.isEmpty, file: file, line: line)
    }
    check([missing, "+" + current], .current(true))
    check([missing, missing, missing, "+" + current], .current(true), adds: 1)
    check([missing, missing, "-" + current], .current(false), adds: 1)
    check([missing, missing], .missing, repair: false)
    check([nil, nil], .unknown)
    check([current], .current(nil))
    check(["-" + current], .current(false))
    check([other, other], .otherCopy)
    check(["+" + current], .current(true), adds: 1, manual: true)
  }
  func testCaptureDenialAndRecheck() {
    let pins = Pins()
    pins.captureFailed(NSError(domain: "unrelated", code: -3801))
    XCTAssertFalse(pins.captureDenied)
    pins.captureFailed(NSError(domain: SCStreamErrorDomain, code: -3801))
    XCTAssertTrue(pins.captureDenied)
    XCTAssertTrue(pins.issue.contains("屏幕录制"))
    pins.captureSucceeded()
    XCTAssertFalse(pins.captureDenied)
    XCTAssertEqual(pins.issue, "")
  }
  func testRestoreWhenDisplayWasUnplugged() {
    let screen = CGRect(x: 0, y: 0, width: 1280, height: 720)
    let original = CGRect(x: -1500, y: 80, width: 865, height: 440)
    let restored = PinGeometry.recoveryPoint(for: original, displays: [screen])
    XCTAssertTrue(screen.contains(CGRect(origin: restored, size: original.size)))
    XCTAssertEqual(
      PinGeometry.recoveryPoint(for: original, displays: [screen, original]), original.origin)
  }
  func testBorderDragPreservesOppositeEdgeAndMinimum() {
    let frame = CGRect(x: -550, y: 70, width: 420, height: 290)
    let minSize = CGSize(width: 144, height: 90)
    for x in [0, 1, 2] {
      for y in [0, 1, 2] {
        let point = CGPoint(x: frame.minX + CGFloat(x) * 210, y: frame.minY + CGFloat(y) * 145)
        let edge = PinBorder.hit(point, in: frame)
        XCTAssertEqual(edge.isEmpty, x == 1 && y == 1)
        let result = edge.adjusting(
          frame, by: CGPoint(x: x == 0 ? 730 : -730, y: y == 0 ? 660 : -660), minimum: minSize)
        XCTAssertEqual(result.width, x == 1 ? frame.width : minSize.width)
        XCTAssertEqual(result.height, y == 1 ? frame.height : minSize.height)
        XCTAssertEqual(x == 0 ? result.maxX : result.minX, x == 0 ? frame.maxX : frame.minX)
        XCTAssertEqual(y == 0 ? result.maxY : result.minY, y == 0 ? frame.maxY : frame.minY)
      }
    }
  }
  func testCaptureContentIgnoresUnusedPixelsWhileResizing() {
    let pixels = CGSize(width: 1520, height: 856)
    XCTAssertEqual(PinFrame.contentsRect(nil, pixels: pixels, scale: 2), PinFrame.full)
    XCTAssertEqual(PinFrame.contentsRect(.zero, pixels: pixels, scale: 2), PinFrame.full)
    XCTAssertEqual(
      PinFrame.contentsRect(
        CGRect(x: 0, y: 0, width: 759.99999, height: 428.00001), pixels: pixels, scale: 2),
      PinFrame.full)
    XCTAssertEqual(
      PinFrame.contentsRect(CGRect(x: 0, y: 0, width: 570, height: 428), pixels: pixels, scale: 2),
      CGRect(x: 0, y: 0, width: 0.75, height: 1))
    XCTAssertEqual(
      PinFrame.contentsRect(CGRect(x: 0, y: 0, width: 1520, height: 428), pixels: pixels, scale: 2),
      CGRect(x: 0, y: 0.5, width: 1, height: 0.5))
    XCTAssertEqual(
      PinFrame.contentsRect(
        CGRect(x: 190, y: 107, width: 380, height: 214), pixels: pixels, scale: 2),
      CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
  }
  func testIntermediateSourceFramesStayCoveredForMixedDrags() {
    let old = CGRect(x: 200, y: 300, width: 500, height: 360)
    for dx: CGFloat in [-120, 0, 120] {
      for dy: CGFloat in [-90, 0, 90] {
        let target = CGRect(
          x: old.minX + dx, y: old.minY + dy, width: old.width - dx, height: old.height - dy)
        let cover = old.union(target)
        let origin = PinGeometry.preResizeOrigin(from: old, to: target)
        XCTAssertTrue(cover.contains(CGRect(origin: origin, size: old.size)))
        XCTAssertTrue(cover.contains(CGRect(origin: origin, size: target.size)))
      }
    }
  }
  func testWindowMinimumPreservesTheOppositeCornerInAXCoordinates() {
    let target = CGRect(x: 450, y: 300, width: 220, height: 140)
    let accepted = CGSize(width: 400, height: 240)
    XCTAssertEqual(
      PinGeometry.anchoredOrigin(target: target, actual: accepted, edge: [.left, .top]),
      CGPoint(x: 270, y: 200))
    XCTAssertEqual(
      PinGeometry.anchoredOrigin(target: target, actual: accepted, edge: [.right, .bottom]),
      target.origin)
  }
  func testHoverGeometryAndClearance() {
    let frame = CGRect(x: -1150, y: 155, width: 681, height: 388)
    let outer = PinFrame.outer(frame)
    XCTAssertEqual(PinFrame.picture(outer), frame)
    for below in [false, true] {
      for k in 0...110 {
        let bar = PinFrame(picture: frame, phase: CGFloat(k) / 100, below: below)
        XCTAssertTrue(outer.contains(bar.bounds))
        XCTAssertTrue(bar.outline.contains(bar.pinCenter))
        XCTAssertFalse(frame.contains(bar.pinCenter))
        XCTAssertTrue(bar.bounds.contains(frame))
      }
    }
    XCTAssertTrue(PinFrame.below(frame, visible: CGRect(x: -1400, y: 0, width: 1400, height: 550)))
    XCTAssertFalse(PinFrame.below(frame, visible: CGRect(x: -1400, y: 0, width: 1400, height: 720)))
  }
  func testResizeTargetsFollowTitleBarOnEitherSide() {
    let picture = CGRect(x: 6, y: 44, width: 720, height: 480)
    for below in [false, true] {
      let chrome = PinFrame(picture: picture, phase: 1, below: below)
      func hit(_ x: CGFloat, _ y: CGFloat) -> PinBorder {
        PinBorder.hit(CGPoint(x: x, y: y), in: picture, chrome: chrome)
      }
      let top = chrome.bounds.maxY - 2
      let bottom = chrome.bounds.minY + 2
      XCTAssertEqual(hit(picture.midX, top), .top)
      XCTAssertEqual(hit(picture.midX, bottom), .bottom)
      XCTAssertEqual(hit(picture.minX + 3, top), [.top, .left])
      XCTAssertEqual(hit(picture.maxX - 3, top), [.top, .right])
      XCTAssertEqual(hit(picture.minX + 3, bottom), [.bottom, .left])
      XCTAssertEqual(hit(picture.maxX - 3, bottom), [.bottom, .right])
      XCTAssertEqual(hit(picture.minX, picture.midY), .left)
      XCTAssertEqual(hit(picture.maxX, picture.midY), .right)
      XCTAssertTrue(hit(picture.midX, chrome.headerY).isEmpty)
      XCTAssertTrue(hit(picture.midX, picture.midY).isEmpty)
      XCTAssertTrue(hit(chrome.pinCenter.x, chrome.pinCenter.y).isEmpty)
    }
  }
  func testCornerOutlineUsesSourceTransparencyAndHasNoBacking() {
    let rounded = PinCorners.Curve.trace(limit: 40, scale: 2) { x, y in
      hypot(Double(max(0, 32 - x)), Double(max(0, 32 - y))) <= 32 ? 255 : 0
    }
    XCTAssertGreaterThan(rounded.width, 8)
    let corners = PinCorners(topLeft: rounded, bottomRight: rounded)
    let rect = CGRect(x: 6, y: 44, width: 600, height: 300)
    for below in [false, true] {
      let chrome = PinFrame(picture: rect, phase: 1, below: below, corners: corners)
      let x = below ? rect.minX + 1 : rect.maxX - 1
      let y = below ? rect.maxY - 1 : rect.minY + 1
      XCTAssertFalse(chrome.outline.contains(CGPoint(x: x, y: y)))
      XCTAssertTrue(chrome.outline.contains(CGPoint(x: rect.maxX + rect.minX - x, y: y)))
      XCTAssertFalse(chrome.material.contains(CGPoint(x: rect.midX, y: rect.midY), using: .evenOdd))
      XCTAssertTrue(chrome.material.contains(chrome.pinCenter, using: .evenOdd))
    }
  }
  func testHoverTiming() {
    let opening = (0...100).map { PinFrame.progress(CGFloat($0) / 100, opening: true) }
    let closing = (0...100).map { PinFrame.progress(CGFloat($0) / 100, opening: false) }
    XCTAssertEqual(opening.first, 0)
    XCTAssertEqual(opening.last, 1)
    XCTAssertGreaterThan(opening.max()!, 1)
    XCTAssertLessThan(opening.max()!, 1.06)
    XCTAssertEqual(closing, closing.sorted())
    XCTAssertEqual(closing.first, 0)
    XCTAssertEqual(closing.last, 1)
  }
}
