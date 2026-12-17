import XCTest

@testable import DeskPilot

private final class FakeRegistry: KeyRegistry {
  var pressed: ((Combo) -> Void)?
  var active: Set<Combo> = []
  var occupied: Combo?
  func acquire(_ combo: Combo) -> String? {
    if combo == occupied { return "occupied" }
    active.insert(combo)
    return nil
  }
  func retainOnly(_ keys: Set<Combo>) { active.formIntersection(keys) }
  func releaseHeld() {}
}

final class WorkflowTests: XCTestCase {
  private let registry = FakeRegistry()
  private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  private var file: URL { folder.appending(path: "rules.json") }
  private lazy var store = Store(file: file, keys: registry)
  private let editor = RuleEditor()
  private let sample = Rule(
    name: "示例", combo: Combo(20, Combo.cmd | Combo.opt), kind: .appleScript, script: "return 2")
  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: folder.path) {
      try FileManager.default.removeItem(at: folder)
    }
  }
  func testCancelEditAndReopen() throws {
    let initial = store.rules
    editor.select(initial[1], in: initial)
    editor.draft.name = "未保存"
    editor.draft.enabled = false
    editor.draft.combo = sample.combo
    XCTAssertTrue(editor.dirty)
    editor.restore(from: store.rules)
    XCTAssertFalse(editor.dirty)
    XCTAssertEqual(editor.draft, initial[1])
    XCTAssertEqual(try Configuration.load(file).rules, initial)
  }
  func testCancelNewAndCopyRestoresLastSelection() {
    editor.select(store.rules.last, in: store.rules)
    let copy = editor.copyRule()
    XCTAssertNil(copy.combo)
    XCTAssertNotEqual(copy.id, editor.original.id)
    for rule in [copy, Rule()] {
      editor.select(rule, in: store.rules)
      XCTAssertFalse(editor.existing)
      editor.draft.script = "return 1"
      editor.restore(from: store.rules)
      XCTAssertTrue(editor.existing)
      XCTAssertEqual(editor.draft, store.rules.last)
    }
  }
  func testDeleteLastAndCancelNew() {
    for rule in store.rules { XCTAssertNil(store.delete(rule)) }
    editor.select(Rule(), in: store.rules)
    editor.restore(from: store.rules)
    XCTAssertFalse(editor.hasSelection)
    XCTAssertTrue(registry.active.isEmpty)
  }
  func testCreateEditDisableRestartDelete() throws {
    let initial = store.rules
    var rule = sample
    XCTAssertNil(store.save(rule))
    XCTAssertEqual(registry.active.count, 3)
    rule.name = "已改名"
    rule.combo = Combo(23, Combo.cmd | Combo.shift)
    XCTAssertNil(store.save(rule))
    XCTAssertFalse(registry.active.contains(sample.combo!))
    rule.enabled = false
    XCTAssertNil(store.save(rule))
    XCTAssertEqual(registry.active.count, 2)
    let reloaded = Store(file: file, keys: FakeRegistry())
    XCTAssertEqual(reloaded.rules.last, rule)
    rule.enabled = true
    XCTAssertNil(reloaded.save(rule))
    XCTAssertNil(reloaded.delete(rule))
    XCTAssertEqual(try Configuration.load(file).rules, initial)
  }
  func testConflictLeavesOldRegistrationAndFileIntact() throws {
    let initial = store.rules
    var edit = initial[1]
    edit.combo = initial[0].combo
    XCTAssertNotNil(store.save(edit))
    edit.combo = sample.combo
    registry.occupied = sample.combo
    XCTAssertEqual(store.save(edit), "occupied")
    XCTAssertEqual(registry.active, Set(initial.compactMap(\.combo)))
    XCTAssertEqual(try Configuration.load(file).rules, initial)
  }
  func testPauseRecordResumeAndRetry() {
    let initial = store.rules
    store.recording = true
    XCTAssertTrue(registry.active.isEmpty)
    store.paused = true
    store.recording = false
    XCTAssertTrue(registry.active.isEmpty)
    registry.occupied = initial[0].combo
    store.paused = false
    XCTAssertEqual(store.errors[initial[0].id], "occupied")
    registry.occupied = nil
    store.reconcile()
    XCTAssertTrue(store.errors.isEmpty)
    XCTAssertEqual(registry.active.count, 2)
  }
  func testFailedWriteRollsBackRegistration() throws {
    let initial = store.rules
    try FileManager.default.removeItem(at: file)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    XCTAssertNotNil(store.save(sample))
    XCTAssertEqual(store.rules, initial)
    XCTAssertEqual(registry.active.count, 2)
  }
  func testBrokenConfigIsReadOnly() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("broken".utf8).write(to: file)
    XCTAssertTrue(store.readOnly)
    XCTAssertNotNil(store.save(sample))
    XCTAssertTrue(registry.active.isEmpty)
    XCTAssertEqual(try Data(contentsOf: file), Data("broken".utf8))
  }
  func testAppOptionsAndValidation() {
    var app = Rule(name: "App", combo: sample.combo, appID: "com.apple.TextEdit")
    for behavior in [Behavior.activate, .toggle] {
      app.behavior = behavior
      XCTAssertNil(app.problem)
    }
    app.behavior = .newWindow
    XCTAssertNotNil(app.problem)
    app.customWindow = "return 123"
    XCTAssertNil(app.problem)
    XCTAssertEqual(TaskSpec.forRule(app).input, app.customWindow)
    XCTAssertNotNil(Store.validate(Rule(), among: []))
    XCTAssertNotNil(Rule(kind: .appleScript, fromFile: true, file: "/tmp").problem)
    XCTAssertNotNil(Rule(kind: .shell, script: "").problem)
  }
  func testAppleFile() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appending(path: "中文 脚本.applescript")
    try Data("return 6 * 7".utf8).write(to: url)
    let rule = Rule(kind: .appleScript, fromFile: true, file: url.path)
    XCTAssertNil(rule.problem)
    let done = expectation(description: "AppleScript file")
    Job().run(.forRule(rule), capture: true) { ok, text in
      XCTAssertTrue(ok, text)
      XCTAssertTrue(text.contains("42"))
      done.fulfill()
    }
    wait(for: [done], timeout: 4)
  }
  func testLargeOutputAndExitStatus() {
    let done = expectation(description: "both pipes")
    let command = "head -c 100000 /dev/zero; head -c 100000 /dev/zero >&2; exit 17"
    Job().run(
      .shell(Rule(kind: .shell, script: command, shell: "/bin/sh", startup: false)), capture: true
    ) { ok, text in
      XCTAssertFalse(ok)
      XCTAssertTrue(text.contains("退出码 17"))
      XCTAssertEqual(text.components(separatedBy: "已截断").count, 3)
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }
  func testStop() {
    let done = expectation(description: "stop")
    let job = Job()
    job.run(TaskSpec(executable: "/bin/sleep", arguments: ["8"]), capture: true) { ok, text in
      XCTAssertFalse(ok)
      XCTAssertEqual(text, "已停止")
      done.fulfill()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { job.stop() }
    wait(for: [done], timeout: 3)
  }
}
