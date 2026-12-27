import AppKit
import XCTest

@testable import DeskPilot

final class MenuIconTests: XCTestCase {
  func testExistingSymbolsAndInvalidBackgrounds() throws {
    let old = Data(#"{"symbol":{"_0":"star.fill"}}"#.utf8)
    let icon = try JSONDecoder().decode(MenuIcon.self, from: old)
    XCTAssertEqual(icon, .symbol("star.fill"))
    XCTAssertNil(icon.background)
    XCTAssertEqual(try JSONEncoder().encode(icon), old)
    let invalid = Data(
      #"{"symbol":{"_0":"star.fill","background":{"red":256,"green":0,"blue":0}}}"#.utf8)
    XCTAssertThrowsError(try JSONDecoder().decode(MenuIcon.self, from: invalid))
  }

  func testSymbolBackgroundsArePerItemAndSurviveBackups() throws {
    var archive = Archive(prefs: Preferences(), tree: MenuTree(), rules: [])
    let colors = [
      SymbolBackground(0x13293D), SymbolBackground(0xFDCA40), SymbolBackground(0x6346C5),
    ]
    for (i, index) in [0, 2, 3].enumerated() {
      var item = archive.tree.entries[index]
      XCTAssertEqual(item.usesSystemIcon, !item.canFollowApp && !item.hasBuiltInIcon)
      item.customIcon = .symbol("star.fill", background: colors[i])
      XCTAssertTrue(item.usesSystemIcon)
      XCTAssertNil(item.iconPNG)
      archive.tree.entries[index] = item
    }
    let data = try JSONEncoder().encode(archive)
    let copy = try JSONDecoder().decode(Archive.self, from: data)
    try copy.validate()
    let top = copy.tree.children(nil)
    let child = try XCTUnwrap(copy.tree.children(top[2].id).first)
    XCTAssertEqual([top[0], top[2], child].compactMap { $0.customIcon?.background }, colors)
    var entry = top[0]
    entry.customIcon = .symbol("heart", background: entry.customIcon?.background)
    XCTAssertEqual(entry.customIcon?.background, colors[0])
    entry.customIcon = .symbol(entry.icon)
    XCTAssertNil(entry.customIcon?.background)
    XCTAssertEqual(entry.icon, "heart")
    entry.customIcon = nil
    XCTAssertFalse(entry.usesSystemIcon)
    XCTAssertNotNil(entry.iconPNG)
  }

  func testColoredSymbolsContainContrastingGlyphAndRoundedBackground() throws {
    for (fill, ink) in [
      (SymbolBackground(0x17327D), UInt8.max), (SymbolBackground(0xFFED91), UInt8.min),
    ] {
      XCTAssertEqual(SymbolBackground(fill.color), fill)
      let image = try XCTUnwrap(MenuIcon.render(symbol: "circle.fill", png: nil, background: fill))
      XCTAssertEqual(image.size, NSSize(width: 16, height: 16))
      XCTAssertFalse(image.isTemplate)
      // Read the rendered sRGB bytes directly, without another color-space conversion.
      let context = try XCTUnwrap(
        CGContext(
          data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
          space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            | CGBitmapInfo.byteOrder32Big.rawValue))
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
      context.scaleBy(x: 2, y: 2)
      image.draw(in: NSRect(origin: .zero, size: image.size))
      NSGraphicsContext.restoreGraphicsState()
      let bytes = Data(
        bytes: try XCTUnwrap(context.data), count: context.bytesPerRow * context.height)
      func pixel(_ x: Int, _ y: Int) -> [UInt8] {
        let start = context.bytesPerRow * y + x * 4
        return Array(bytes[start..<start + 4])
      }
      XCTAssertEqual(pixel(0, 0)[3], 0)
      XCTAssertEqual(pixel(16, 1), [fill.red, fill.green, fill.blue, 255])
      XCTAssertEqual(pixel(16, 16), [ink, ink, ink, 255])
    }
  }

  func testCreateFileFolderUsesAdaptiveIconAndRespectsOverrides() throws {
    var folder = try XCTUnwrap(MenuEntry.defaults.first(where: { $0.group }))
    XCTAssertEqual(folder.icon, "folder.badge.plus")
    XCTAssertFalse(folder.usesSystemIcon)
    XCTAssertNil(folder.fileIcon)
    let template = try XCTUnwrap(MenuIcon.render(symbol: folder.icon, png: nil))
    XCTAssertTrue(template.isTemplate)
    folder.customIcon = .symbol("heart")
    XCTAssertNil(folder.fileIcon)
    XCTAssertTrue(folder.usesSystemIcon)
    XCTAssertEqual(folder.icon, "heart")
    folder.customIcon = nil
    folder.name = "我的文档"
    XCTAssertEqual(folder.icon, "folder.badge.plus")
    XCTAssertNil(MenuEntry(name: "工具", group: true).fileIcon)
    XCTAssertFalse(MenuEntry.formats.contains("folder"))
  }

  func testCopyPathUsesBuiltInArtworkUnlessCustomized() throws {
    var item = MenuEntry.copyPath
    XCTAssertTrue(item.hasBuiltInIcon)
    XCTAssertFalse(item.usesSystemIcon)
    XCTAssertEqual(item.fileIcon, .copyPath)
    XCTAssertFalse(MenuEntry.formats.contains(FileMenuIcon.copyPath.rawValue))
    item.customIcon = .symbol("doc.on.clipboard")
    XCTAssertNil(item.fileIcon)
    XCTAssertTrue(item.usesSystemIcon)
    item.customIcon = nil
    item.name = "自定义名称"
    XCTAssertEqual(item.fileIcon, .copyPath)
    item.action = nil
    XCTAssertNil(item.fileIcon)
  }

  func testFileIconsFollowFormatWithoutOverridingCustomChoices() throws {
    var entry = MenuEntry(name: "创建文件")
    XCTAssertEqual(MenuEntry.formats, ["txt", "md", "docx", "json", "html", "swift", "py", "sh"])
    for ext in MenuEntry.formats {
      entry.ext = ext
      XCTAssertEqual(entry.fileIcon?.rawValue, ext)
      XCTAssertFalse(entry.usesSystemIcon)
      XCTAssertNil(entry.iconPNG)
      entry.customIcon = .symbol("doc.badge.plus")
      XCTAssertTrue(entry.usesSystemIcon)
      XCTAssertNil(entry.fileIcon)
      entry.customIcon = .picture(Data())
      XCTAssertNil(entry.fileIcon)
      entry.customIcon = nil
      XCTAssertEqual(entry.fileIcon?.rawValue, ext)
    }
    entry.ext = nil
    XCTAssertNil(entry.fileIcon)
  }

  @MainActor
  func testFileIconsHaveDistinctLightAndDarkMenuArtwork() throws {
    var rendered = Set<Data>()
    for type in FileMenuIcon.allCases {
      for dark in [false, true] {
        let image = type.image(size: 16, dark: dark)
        XCTAssertEqual(image.size, NSSize(width: 16, height: 16))
        XCTAssertFalse(image.isTemplate)
        let rep = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
        XCTAssertTrue(rendered.insert(try XCTUnwrap(rep.representation(using: .png, properties: [:]))).inserted)
        XCTAssertEqual(rep.colorAt(x: 0, y: 0)?.alphaComponent, 0)
        var marks = 0
        for y in (rep.pixelsHigh / 3)..<(rep.pixelsHigh * 4 / 5) {
          for x in (rep.pixelsWide / 4)..<(rep.pixelsWide * 3 / 4) {
            let color = try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
            guard color.alphaComponent > 0.8 else { continue }
            let brightness = (color.redComponent + color.greenComponent + color.blueComponent) / 3
            if dark ? brightness < 0.33 : brightness > 0.70 { marks += 1 }
          }
        }
        XCTAssertGreaterThan(marks, 2, "\(type) dark=\(dark) needs a legible glyph")
      }
    }
  }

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
    XCTAssertFalse(archive.tree.entries[0].usesSystemIcon)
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
