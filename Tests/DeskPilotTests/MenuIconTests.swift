import AppKit
import XCTest

@testable import DeskPilot

final class MenuIconTests: XCTestCase {
  func testDefaultAndLegacyEntries() throws {
    let tree = MenuTree()
    let data = try JSONEncoder().encode(tree)
    XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("customIcon"))
    let decoded = try JSONDecoder().decode(MenuTree.self, from: data)
    XCTAssertEqual(tree, decoded)
    for var item in decoded.entries {
      let name = item.icon
      let initialPNG = item.iconPNG
      item.customIcon = .symbol("star.fill")
      XCTAssertEqual(item.icon, "star.fill")
      XCTAssertNil(item.iconPNG)
      item.customIcon = nil
      XCTAssertEqual(item.icon, name)
      XCTAssertEqual(item.iconPNG, initialPNG)
    }
  }

  func testApplicationIconFollowsTargetAndFallsBack() throws {
    var item = MenuEntry.defaults[0]
    try item.validate([item])
    let original = try XCTUnwrap(item.iconPNG)
    XCTAssertEqual(
      MenuIcon.render(symbol: item.icon, png: original)?.size, NSSize(width: 16, height: 16))
    item.rule.appID = "com.apple.finder"
    XCTAssertNotEqual(original, try XCTUnwrap(item.iconPNG))
    item.rule.appID = "invalid.deskpilot.fixture.missing"
    XCTAssertNil(item.iconPNG)
    XCTAssertNotNil(MenuIcon.render(symbol: item.icon, png: nil))
    item.rule.kind = .shell
    item.rule.script = "true"
    XCTAssertFalse(item.canFollowApp)
    XCTAssertNil(item.iconPNG)
    try item.validate([item])
  }

  func testArchivePreservesNestedIconsAndTransparentThumbnail() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    let art = root.appending(path: "Resources/Artwork/Flight@2x.png")
    let png = try XCTUnwrap(MenuIcon.thumbnail(at: art))
    XCTAssertLessThanOrEqual(png.count, MenuIcon.maxBytes)
    let rep = try XCTUnwrap(NSBitmapImageRep(data: png))
    XCTAssertEqual(rep.pixelsWide, 64)
    XCTAssertEqual(rep.pixelsHigh, 64)
    XCTAssertEqual(rep.colorAt(x: 32, y: 0)?.alphaComponent, 0)
    XCTAssertGreaterThan(rep.colorAt(x: 32, y: 32)?.alphaComponent ?? 0, 0.9)
    var archive = Archive(prefs: Preferences(), tree: MenuTree(), rules: [])
    archive.tree.entries[0].customIcon = .picture(png)
    archive.tree.entries[2].customIcon = .symbol("star.fill")
    archive.tree.entries[3].customIcon = .picture(png)
    let data = try JSONEncoder().encode(archive)
    XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(art.lastPathComponent))
    let copy = try JSONDecoder().decode(Archive.self, from: data)
    try copy.validate()
    XCTAssertEqual(copy.tree, archive.tree)
    var app = copy.tree.entries[0]
    XCTAssertEqual(app.iconPNG, png)
    app.rule.appID = "com.apple.finder"
    XCTAssertEqual(app.iconPNG, png)
    app.customIcon = nil
    XCTAssertNotEqual(try XCTUnwrap(app.iconPNG), png)
    let group = copy.tree.children(nil)[2]
    XCTAssertEqual(group.icon, "star.fill")
    XCTAssertEqual(copy.tree.children(group.id).first?.iconPNG, png)
    XCTAssertEqual(MenuIcon.render(symbol: "doc", png: png)?.isTemplate, false)
  }

  func testBadImagesDoNotReachFinder() throws {
    var group = MenuEntry.defaults[2]
    XCTAssertNil(group.iconPNG)
    for bytes in [Data([0, 1, 2]), Data(count: MenuIcon.maxBytes + 1)] {
      group.customIcon = .picture(bytes)
      XCTAssertThrowsError(try group.validate([group]))
      XCTAssertNil(MenuIcon.pictureImage(bytes, size: 16))
      XCTAssertNotNil(MenuIcon.render(symbol: group.icon, png: bytes))
    }
    XCTAssertNil(MenuIcon.thumbnail(at: URL(string: "https://example.org/test.png")!))
  }

  func testSystemSymbolChoicesExist() {
    for name in MenuSymbols.common {
      XCTAssertNotNil(NSImage(systemSymbolName: name, accessibilityDescription: nil), name)
    }
    XCTAssertEqual(Set(MenuSymbols.common).count, MenuSymbols.common.count)
  }
}
