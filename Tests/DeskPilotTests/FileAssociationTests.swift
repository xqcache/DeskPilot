import AppKit
import UniformTypeIdentifiers
import XCTest

@testable import DeskPilot

final class FileAssociationTests: XCTestCase {
  private let first = URL(fileURLWithPath: "/Applications/TestApp-A.app")
  private let other = URL(fileURLWithPath: "/Applications/TestApp-B.app")
  private func rows(_ custom: [String] = []) -> [FileAssociation] {
    FileAssociation.list(custom: custom, current: { _ in nil })
  }
  func testOnlyDuplicatesIsSilentNoOp() throws {
    let previous = rows(["dpcustom"])
    let result = try FileAssociation.additions(
      ".md, MD；.jpg，.JPEG .jpeg .dpcustom、DPCUSTOM", existing: previous)
    XCTAssertTrue(result.isEmpty)
  }
  func testMixedPasteIncludesOnlyNewTypesOnce() throws {
    let existing = rows(["dpexisting"])
    let additions = try FileAssociation.additions(
      "  .dpexisting, .DpNew ．DPNEW，.txt；.jpg\n dp2;DP2", existing: existing)
    XCTAssertEqual(additions, ["dpnew", "dp2"])
    let reloaded = rows(["dpexisting"] + additions)
    XCTAssertTrue(
      try FileAssociation.additions("Dp2;.dPNew  DPEXISTING", existing: reloaded).isEmpty)
  }
  func testAliasAndValidation() throws {
    XCTAssertEqual(try FileAssociation.additions(".jpeg .JPG", existing: []), ["jpeg"])
    for bad in [".", "../secret", "x.txt", "file/name", "*.jpg", "bad:ext", ".app"] {
      XCTAssertThrowsError(try FileAssociation.additions("dp1 " + bad, existing: []))
    }
  }
  func testOrderFiltersAndReloadDeduplication() throws {
    let items = rows(["zzzcustom", "aaacustom", "ZZZCUSTOM", "jpeg"])
    XCTAssertEqual(Set(items.map(\.id)).count, items.count)
    XCTAssertEqual(
      items.filter(ExtensionGroup.custom.includes).map { $0.suffixes[0] },
      ["aaacustom", "zzzcustom"])
    XCTAssertTrue(
      zip(items, items.dropFirst()).allSatisfy { a, b in
        a.suffixes[0].localizedStandardCompare(b.suffixes[0]) == .orderedAscending
      })
    let pictures = items.filter(ExtensionGroup.images.includes)
    XCTAssertEqual(pictures.filter { $0.matches(" .JPEG ") }.count, 1)
    XCTAssertTrue(pictures.contains { $0.suffixes.contains("png") })
    XCTAssertFalse(pictures.contains { $0.suffixes.contains("txt") })
    for item in items where !item.custom {
      let groups = ExtensionGroup.allCases.filter { $0 != .all && $0.includes(item) }
      XCTAssertEqual(groups.count, 1, item.title)
    }
  }
  func testAddAndConfigureNeverWritesExistingAssociations() async throws {
    let old = rows(["dpcustom"])
    let new = try FileAssociation.additions("dpcustom .png dpother .DPOther", existing: old)
    let all = rows(["dpcustom"] + new)
    let selected = all.filter { $0.custom && new.contains($0.suffixes[0]) }
    let saved = try XCTUnwrap(selected.first)
    var written = [String: URL]()
    let client = DefaultAppClient(
      current: { written[$0.identifier] }, candidates: { _ in [] },
      set: { written[$1.identifier] = $0 })
    let result = await client.apply(other, to: selected)
    XCTAssertEqual(result.completed, 1)
    XCTAssertEqual(written, [saved.id: other])
  }
  func testBatchSkipsRepeatedTypesAndUnchangedApps() async throws {
    var state = [String: URL]()
    state[UTType.jpeg.identifier] = first
    let client = DefaultAppClient(
      current: { state[$0.identifier] }, candidates: { _ in [self.first, self.first, self.other] },
      set: {
        XCTAssertNil(state[$1.identifier])
        state[$1.identifier] = $0
      })
    let rows = FileAssociation.list(custom: [], current: client.current)
    let images = rows.filter(ExtensionGroup.images.includes)
    XCTAssertEqual(client.options(for: try XCTUnwrap(images.first)), [first, other])
    let result = await client.apply(first, to: images + images)
    XCTAssertEqual(result.completed, images.count)
    XCTAssertTrue(result.failures.isEmpty)
    XCTAssertEqual(Set(state.keys), Set(images.map(\.id)))
  }
  func testCancelStopsRemainingRequests() async {
    var count = 0
    let client = DefaultAppClient(
      current: { _ in nil }, candidates: { _ in [] },
      set: { _, _ in
        count += 1
        throw CocoaError(.userCancelled)
      })
    let result = await client.apply(first, to: rows())
    XCTAssertTrue(result.cancelled)
    XCTAssertEqual(count, 1)
    XCTAssertEqual(result.completed, 0)
  }
  func testStaleOrUnconfirmedChangesAreNotReportedAsSuccess() async throws {
    let sample = Array(rows().prefix(3))
    var written = [String: URL]()
    written[sample[0].id] = other
    let client = DefaultAppClient(
      current: { written[$0.identifier] }, candidates: { _ in [] },
      set: { app, type in
        XCTAssertNotEqual(type, sample[0].type)
        if type == sample[2].type { written[type.identifier] = app }
      })
    let result = await client.apply(first, to: sample)
    XCTAssertEqual(result.completed, 1)
    XCTAssertEqual(result.failures.count, 2)
    XCTAssertEqual(written[sample[0].id], other)
  }
}
