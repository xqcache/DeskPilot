import XCTest

@testable import DeskPilot

final class IntegrationTests: XCTestCase {
  func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      "试验 ' $(echo foo) \(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    addTeardownBlock { try FileManager.default.removeItem(at: url) }
    return url
  }
  func testGrouping() throws {
    var tree = MenuTree()
    let group = tree.entries[2]
    XCTAssertEqual(
      tree.children(group.id, .background).map(\.name), ["创建 TXT", "创建 Markdown", "创建 DOCX"])
    tree.entries[2].scenes = [.folder]
    XCTAssertEqual(tree.visible(.file).count, 2)
    tree.move(tree.entries[4], -1)
    tree.entries[0].parent = group.id
    XCTAssertEqual(tree.children(nil, .folder).count, 2)
    tree.remove(group.id)
    XCTAssertEqual(tree.entries.map(\.ext), [nil, nil, "md", "txt", "docx"])
    XCTAssertTrue(tree.entries.allSatisfy { $0.parent == nil })
  }
  func testPathsAndFiles() throws {
    let dir = try folder()
    let item = MenuTree().entries[5]
    let a = try item.create(in: dir)
    let b = try item.create(in: dir)
    XCTAssertEqual(b.lastPathComponent, "新建文档 2.docx")
    let zip = Process()
    zip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    zip.arguments = ["-t", a.path]
    try zip.run()
    zip.waitUntilExit()
    XCTAssertEqual(zip.terminationStatus, 0)
    XCTAssertEqual(
      try MenuEntry.targets([a.path, b.path, dir.path], dirs: true).map(\.path), [dir.path])
    XCTAssertThrowsError(try MenuEntry(name: "X", ext: "txt", base: "../bad").create(in: dir))
    XCTAssertThrowsError(try MenuEntry.targets(["../tmp"], dirs: false))
  }
  func testArguments() throws {
    let dir = try folder()
    let args = [dir.path, "新 建 $2"]
    var rule = Rule(
      kind: .shell, script: "printf '%s|%s' \"$1\" \"$2\"", directory: dir.path, startup: false)
    let file = dir.appendingPathComponent("demo.sh")
    try rule.script.write(to: file, atomically: true, encoding: .utf8)
    let specs = [
      TaskSpec.shell(rule, paths: args),
      TaskSpec.apple(
        "on run argv\nreturn (item 1 of argv) & \"|\" & (item 2 of argv)\nend run", args: args),
    ]
    rule.fromFile = true
    rule.file = file.path
    for spec in specs + [TaskSpec.shell(rule, paths: args)] {
      let e = expectation(description: "argv")
      Job().run(spec, capture: true) { ok, text in
        XCTAssertTrue(ok, text)
        XCTAssertTrue(text.contains(args.joined(separator: "|")), text)
        e.fulfill()
      }
      wait(for: [e], timeout: 8)
    }
  }
  func testSettings() throws {
    var settings = Preferences()
    settings.modes["com.demo"] = .keys
    XCTAssertEqual(
      try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(settings)), settings)
    XCTAssertEqual(settings.mode("com.demo"), .keys)
    XCTAssertTrue(Trigger.ctrl.matches(.maskControl))
    XCTAssertFalse(Trigger.both.matches(.maskControl))
    var s = SmoothScroller()
    s.configure(durationMs: 180)
    s.feed(145)
    var total = 0.0
    for _ in 0..<150 { total += s.advance(dtMs: 10) }
    XCTAssertEqual(total, 145, accuracy: 0.01)
  }

  func testSceneFilteringAndArchive() throws {
    var archive = Archive(prefs: Preferences(), tree: MenuTree(), rules: Rule.defaults())
    try archive.validate()
    let id = archive.tree.entries[2].id
    archive.tree.entries[3].enabled = false
    archive.tree.entries[4].scenes = [.file]
    archive.tree.entries[5].scenes = [.folder]
    XCTAssertFalse(archive.tree.children(nil, .multiple).contains { $0.id == id })
    XCTAssertEqual(archive.tree.children(id, .file).first?.ext, "md")
    archive.tree.entries[2].parent = id
    XCTAssertThrowsError(try archive.validate())
    archive.tree.entries[2].parent = nil
    archive.tree.entries[2].id = UUID()
    XCTAssertThrowsError(try archive.validate())
  }
  func testPreviewAndInternalActions() {
    var item = MenuEntry(name: "示例", rule: Rule(kind: .shell, script: "true"))
    XCTAssertTrue(item.describe(.multiple).contains("$3"))
    item.directories = true
    XCTAssertFalse(item.describe(.multiple).contains("$3"))
    item.rule.kind = .builtin
    XCTAssertThrowsError(try item.validate([item]))
    let r = Runner()
    var sent: Builtin?
    r.internalAction = {
      sent = $0
      return nil
    }
    r.perform(Rule(kind: .builtin, builtin: .quick), test: true)
    XCTAssertEqual(sent, .quick)
    XCTAssertEqual(r.output, "已执行")
  }
  func testDDCChecksum() {
    var bytes: [UInt8] = [0x82, 1, 0x10]
    XCTAssertEqual(Arm64DDC.checksum(chk: 0x6e, data: &bytes, start: 0, end: 2), 0xfd)
  }
}
