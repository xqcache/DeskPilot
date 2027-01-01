import AppKit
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
    XCTAssertEqual(tree.visible(.file).count, 3)
    tree.move(tree.entries[4], -1)
    tree.entries[0].parent = group.id
    XCTAssertEqual(tree.children(nil, .folder).count, 3)
    tree.remove(group.id)
    XCTAssertEqual(tree.entries.map(\.ext), [nil, nil, "md", "txt", "docx", nil])
    XCTAssertTrue(tree.entries.allSatisfy { $0.parent == nil })
  }
  func testCopyPathScenesAndValidation() throws {
    var tree = MenuTree()
    for scene in SceneKind.allCases {
      let items = tree.children(nil, scene).filter { $0.action == .copyPath }
      XCTAssertEqual(items.map(\.name), ["复制路径"])
    }
    var item = MenuEntry.copyPath
    XCTAssertNoThrow(try item.validate(tree.entries))
    XCTAssertFalse(item.canFollowApp)
    XCTAssertEqual(item.describe(.background), "/Users/demo/Documents/DeskPilot")
    XCTAssertEqual(item.describe(.file), "\"/Users/demo/Documents/DeskPilot/使用 说明.md\"")
    XCTAssertEqual(item.describe(.folder), "/Users/demo/Documents/DeskPilot/子目录")
    XCTAssertEqual(item.describe(.multiple).split(separator: "\n").count, 3)
    item.directories = true
    XCTAssertThrowsError(try item.validate(tree.entries))
    tree.enabled = false
    XCTAssertFalse(tree.visible(.file).contains { $0.action == .copyPath })
  }

  // A previously saved off switch is a deliberate preference, not a default.
  func testCopyPathBackgroundPreferenceSurvivesReload() throws {
    var tree = MenuTree()
    let index = try XCTUnwrap(tree.entries.firstIndex { $0.id == MenuEntry.copyPath.id })
    tree.entries[index].scenes.remove(.background)
    let saved = try JSONDecoder().decode(MenuTree.self, from: JSONEncoder().encode(tree))
    XCTAssertFalse(saved.visible(.background).contains { $0.action == .copyPath })
    XCTAssertTrue(saved.visible(.file).contains { $0.action == .copyPath })
  }

  func testCopyPathMigrationPreservesExistingMenusAndDeletion() throws {
    let encoder = JSONEncoder(), decoder = JSONDecoder()
    var original = MenuTree()
    original.remove(MenuEntry.copyPath.id)
    original.entries[0].enabled = false
    original.entries[1].name = "自定义菜单"
    var old = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(original)) as? [String: Any])
    old.removeValue(forKey: "version")
    let data = try JSONSerialization.data(withJSONObject: old)
    var upgraded = try decoder.decode(MenuTree.self, from: data)
    XCTAssertEqual(upgraded.entries, original.entries + [.copyPath])
    XCTAssertEqual(try decoder.decode(MenuTree.self, from: data), upgraded)
    let index = try XCTUnwrap(upgraded.entries.firstIndex { $0.action == .copyPath })
    upgraded.entries[index].enabled = false
    let saved = try decoder.decode(MenuTree.self, from: encoder.encode(upgraded))
    XCTAssertFalse(saved.visible(.folder).contains { $0.action == .copyPath })
    upgraded.remove(MenuEntry.copyPath.id)
    XCTAssertEqual(try decoder.decode(MenuTree.self, from: encoder.encode(upgraded)), original)
  }

  func testVersionTwoRenamesOnlyDefaultCopyPathAndUpgradesFolder() throws {
    func upgraded(_ name: String) throws -> MenuTree {
      var tree = MenuTree()
      let i = try XCTUnwrap(tree.entries.firstIndex { $0.id == MenuEntry.copyPath.id })
      tree.entries[i].name = name
      tree.entries[i].rule.name = name
      tree.entries[i].enabled = false
      tree.entries[2].fileGroup = nil
      tree.entries.append(MenuEntry(name: "复制文件路径"))
      let data = try JSONEncoder().encode(tree)
      var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
      old["version"] = 2
      return try JSONDecoder().decode(MenuTree.self, from: JSONSerialization.data(withJSONObject: old))
    }
    let tree = try upgraded("复制文件路径")
    let items = tree.entries.filter { $0.action == .copyPath }
    XCTAssertEqual(items.map(\.name), ["复制路径"])
    XCTAssertEqual(items.first?.rule.name, "复制路径")
    XCTAssertEqual(items.first?.enabled, false)
    XCTAssertEqual(tree.entries.last?.name, "复制文件路径")
    XCTAssertEqual(tree.entries[2].icon, "folder.badge.plus")
    XCTAssertEqual(try upgraded("我的路径").entries.first { $0.action == .copyPath }?.name, "我的路径")
  }

  @MainActor
  func testCopyPathQuotesOnlyPathsWithSpacesInSelectionOrder() throws {
    let dir = try folder()
    let file = dir.appendingPathComponent("报告 #100% 中文.txt")
    try Data().write(to: file)
    let link = dir.appendingPathComponent("链接")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let plain = URL(fileURLWithPath: "/tmp", isDirectory: true)
    let cases: [([URL], String)] = [
      ([plain], "/tmp"),
      ([file], "\"\(file.path)\""),
      ([dir], "\"\(dir.path)\""),
      ([file, plain, link], "\"\(file.path)\"\n/tmp\n\"\(link.path)\""),
    ]
    for (selection, expected) in cases {
      let targets = try MenuEntry.targets(selection.map(\.path), dirs: false)
      try MenuEntry.copyPaths(targets, to: board)
      XCTAssertEqual(board.string(forType: .string), expected)
      XCTAssertNil(board.data(forType: .fileURL))
    }
    let prior = board.string(forType: .string)
    XCTAssertThrowsError(try MenuEntry.copyPaths([], to: board))
    XCTAssertEqual(board.string(forType: .string), prior)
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

extension IntegrationTests {
  @MainActor func testDisplayChangesRetainOnlySameScreens() {
    let monitors = Monitors()
    let a = Monitors.Display(id: 4001, name: "A", identity: "first")
    let b = Monitors.Display(id: 4002, name: "B", identity: "second")
    monitors.scan(hardware: false, screens: [a, b])
    monitors.list[0].maxBright = 90
    monitors.list[0].maxVolume = 30
    monitors.list[0].software = false
    monitors.list[0].dim = 65
    monitors.scan(hardware: false, screens: [b, a])
    XCTAssertEqual(monitors.list[0].maxBright, 90)
    XCTAssertEqual(monitors.list[0].maxVolume, 30)
    XCTAssertFalse(monitors.list[0].software)
    XCTAssertEqual(monitors.list[0].dim, 65)
    monitors.list[1].dim = 75
    let replacement = Monitors.Display(id: a.id, name: "A", identity: "third")
    monitors.scan(hardware: false, screens: [replacement, b])
    XCTAssertEqual(monitors.list[0].dim, 100)
    XCTAssertEqual(monitors.list[0].maxBright, 0)
    XCTAssertTrue(monitors.list[0].software)
    XCTAssertEqual(monitors.list[1].dim, 75)
    monitors.setPaused(true)
    monitors.scan(hardware: false, screens: [b])
    XCTAssertTrue(monitors.list.isEmpty)
    monitors.setPaused(false)
    monitors.scan(hardware: false, screens: [Monitors.Display(id: 4003, name: "B", identity: b.identity)])
    XCTAssertEqual(monitors.list.first?.dim, 75)
    monitors.reset()
  }
}

extension IntegrationTests {
  func testFinderBatchRetryCreatesOnlyFailedTargets() throws {
    let root = try folder()
    let a = root.appending(path: "A", directoryHint: .isDirectory)
    let b = root.appending(path: "B", directoryHint: .isDirectory)
    let fm = FileManager.default
    for dir in [a, b] { try fm.createDirectory(at: dir, withIntermediateDirectories: false) }
    let targets = try MenuEntry.targets([a.path, b.path, a.path], dirs: true)
    let item = MenuEntry(name: "TXT", scenes: [.multiple], ext: "txt")
    try fm.removeItem(at: b)
    let first = try item.createFiles(in: targets)
    XCTAssertEqual(first.files.count, 1)
    XCTAssertEqual(first.failed.map(\.path), [b.path])
    XCTAssertTrue(first.message?.contains(b.path) == true)
    try fm.createDirectory(at: b, withIntermediateDirectories: false)
    let retry = try item.createFiles(in: targets, retry: first.failed.map(\.path))
    XCTAssertNil(retry.message)
    XCTAssertEqual(retry.files.count, 1)
    for dir in [a, b] {
      XCTAssertEqual(try fm.contentsOfDirectory(atPath: dir.path), [item.base + ".txt"])
    }
    XCTAssertThrowsError(try item.createFiles(in: targets, retry: [root.path]))
    XCTAssertThrowsError(try item.createFiles(in: targets, retry: []))
  }
}
