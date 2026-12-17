import AppKit
import XCTest

@testable import DeskPilot

final class FinderRenameTests: XCTestCase {
  func testStemWithVisibleOrHiddenExtension() throws {
    for ext in MenuEntry.formats {
      let stem = "卷宗.草稿🌱 2"
      let file = URL(fileURLWithPath: "/tmp/\(stem).\(ext)")
      for text in [file.lastPathComponent, stem] {
        let range = try XCTUnwrap(FinderRename.nameRange(file: file, text: text))
        XCTAssertEqual(range.location, 0)
        XCTAssertEqual(range.length, stem.utf16.count)
      }
    }
  }

  func testEditorUnicodeRepresentationAndEditedText() throws {
    let file = URL(fileURLWithPath: "/tmp/café.md")
    let decomposed = "cafe\u{301}.md"
    XCTAssertEqual(FinderRename.nameRange(file: file, text: decomposed)?.length, 5)
    XCTAssertNil(FinderRename.nameRange(file: file, text: "café 2.md"))
    XCTAssertNil(FinderRename.nameRange(file: file, text: "café.txt"))
    XCTAssertNil(FinderRename.nameRange(file: file, text: ""))
  }

  func testOnlyRecentCreatedFilesAreAccepted() throws {
    let temp = FileManager.default.temporaryDirectory.appending(
      path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: temp) }
    let entry = MenuEntry(name: "测试", ext: "txt")
    let first = try entry.create(in: temp)
    let second = try entry.create(in: temp)
    XCTAssertEqual(second.lastPathComponent, "新建文档 2.txt")
    func request(_ url: URL) -> URL? {
      FinderReveal.requestedFile(["DESKPILOT_CREATED_FILE": url.path])
    }
    XCTAssertEqual(request(second)?.path, second.path)
    XCTAssertNil(request(temp))
    XCTAssertNil(request(temp.appending(path: "未创建.txt")))
    let link = temp.appending(path: "link.txt")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: first)
    XCTAssertNil(request(link))
    try FileManager.default.setAttributes(
      [.creationDate: Date(timeIntervalSinceNow: -30)], ofItemAtPath: first.path)
    XCTAssertNil(request(first))
  }
}
