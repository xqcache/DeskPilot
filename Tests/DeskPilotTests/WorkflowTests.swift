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

extension WorkflowTests {
  private func isolatedStorage() throws -> SettingsStorage {
    let name = "DeskPilot-storage-" + UUID().uuidString
    let d = try XCTUnwrap(UserDefaults(suiteName: name))
    addTeardownBlock { d.removePersistentDomain(forName: name) }
    return SettingsStorage(defaults: d, directory: folder)
  }

  func testDamagedInputsSurviveStartupAndFailedRestore() throws {
    let storage = try isolatedStorage()
    let broken = Data("broken".utf8)
    storage.defaults.set(broken, forKey: "preferences")
    try PrivateFiles.write(broken, to: storage.menu)
    try PrivateFiles.write(broken, to: file)
    XCTAssertFalse(storage.loadPreferences().keys)
    XCTAssertFalse(storage.loadMenu().enabled)
    XCTAssertTrue(store.readOnly)
    XCTAssertThrowsError(try storage.save(Preferences()))
    XCTAssertThrowsError(try storage.save(MenuTree()))
    XCTAssertNotNil(store.replace(Rule.defaults()))
    let archive = Archive(prefs: Preferences(), tree: MenuTree(), rules: [sample],
                          language: "en", dashboard: QuickLayout("mouse,pin").storage,
                          extensions: "log")
    XCTAssertThrowsError(try storage.restore(archive, keepOriginals: true) { data, url in
      if url == self.file { throw CocoaError(.fileWriteNoPermission) }
      try PrivateFiles.write(data, to: url)
    })
    for url in [storage.menu, file] { XCTAssertEqual(try Data(contentsOf: url), broken) }
    XCTAssertEqual(storage.defaults.data(forKey: "preferences"), broken)
    XCTAssertNil(storage.defaults.string(forKey: AppLanguage.preference))
    XCTAssertTrue(storage.blocked)
    try storage.restore(archive, keepOriginals: true)
    store.didRestore(archive.rules)
    XCTAssertFalse(store.readOnly)
    XCTAssertFalse(storage.blocked)
    XCTAssertEqual(try Configuration.load(file).rules, [sample])
    XCTAssertEqual(try MenuTree.load(storage.menu), archive.tree)
    XCTAssertEqual(storage.defaults.string(forKey: "dashboard.modules"), archive.dashboard)
    XCTAssertEqual(storage.defaults.string(forKey: AppLanguage.preference), "en")
    XCTAssertEqual(storage.defaults.string(forKey: "finderExtraExtensions"), "log")
    let copies = try FileManager.default.contentsOfDirectory(at: folder.appending(path: "Recovery"),
                                                              includingPropertiesForKeys: nil)
    let copy = try XCTUnwrap(copies.first)
    for name in ["menu.json", "rules.json", "preferences.json"] {
      XCTAssertEqual(try Data(contentsOf: copy.appending(path: name)), broken)
    }
  }

  func testUnknownMenuVersionProtectedAndNewFilesPrivate() throws {
    let storage = try isolatedStorage()
    let dbURL = folder.appending(path: "statistics.sqlite3")
    let db = try StatisticsDB(url: dbURL)
    try db.exec("CREATE TABLE sample (n INTEGER)")
    try Configuration(rules: [sample]).save(file)
    try MenuTree().save(storage.menu)
    let fm = FileManager.default
    for url in [folder, file, storage.menu, dbURL, URL(fileURLWithPath: dbURL.path + "-wal"),
                URL(fileURLWithPath: dbURL.path + "-shm")] {
      XCTAssertEqual(try fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int,
                     url == folder ? 0o700 : 0o600)
    }
    let future = Data(#"{"version":999,"entries":[],"enabled":true}"#.utf8)
    try future.write(to: storage.menu)
    XCTAssertFalse(storage.loadMenu().enabled)
    XCTAssertThrowsError(try storage.save(MenuTree()))
    XCTAssertEqual(try Data(contentsOf: storage.menu), future)
  }

  func testPauseIsBoundToSessionInsteadOfPersistentMenu() throws {
    let storage = try isolatedStorage()
    try storage.save(MenuTree())
    let original = try Data(contentsOf: storage.menu)
    XCTAssertFalse(FinderPause.active(in: folder))
    do {
      let pause = try FinderPause(directory: folder)
      withExtendedLifetime(pause) { XCTAssertTrue(FinderPause.active(in: folder)) }
    }
    XCTAssertFalse(FinderPause.active(in: folder))
    XCTAssertEqual(try Data(contentsOf: storage.menu), original)
  }

  func testOfflineShortcutsCanBeDisabledAndRestoredWithoutReactivation() throws {
    _ = store
    let path = folder.appending(path: "temporary.sh")
    try Data("true".utf8).write(to: path)
    var r = Rule(name: "External", combo: sample.combo, kind: .shell, fromFile: true, file: path.path)
    XCTAssertNil(store.save(r))
    try FileManager.default.removeItem(at: path)
    var archive = Archive(prefs: Preferences(), tree: MenuTree(), rules: [r])
    r.enabled = false
    XCTAssertNil(store.save(r))
    XCTAssertFalse(registry.active.contains(try XCTUnwrap(r.combo)))
    r.enabled = true
    XCTAssertNotNil(store.save(r))
    r.combo = nil
    archive.tree.entries.append(MenuEntry(name: "External", rule: r))
    var remote = RemotePreferences()
    remote.change(.ok, app: "A", plan: KeyPlan(.rule(r)))
    XCTAssertTrue(remote.addProfile("Profile", copying: true))
    archive.prefs.remote = remote
    var mouse = MouseConfig()
    mouse.profiles["|"] = MouseProfile(actions: [MouseKey.slot(3): .run(.rule(r))])
    archive.prefs.mouseConfig = mouse
    let restored = try JSONDecoder().decode(Archive.self, from: archive.encoded()).prepared()
    XCTAssertEqual(restored.offline.count, 5)
    XCTAssertFalse(restored.archive.rules[0].enabled)
    XCTAssertEqual(restored.archive.tree.entries.last?.enabled, false)
    r.enabled = false
    XCTAssertEqual(restored.archive.prefs.mouseConfig?.profiles["|"]?.actions[MouseKey.slot(3)],
                   .run(.rule(r)))
    XCTAssertEqual(restored.archive.prefs.remote?.mapping(.ok, app: "A").tap, .rule(r))
    archive.rules[0].shell = "/invalid"
    XCTAssertThrowsError(try archive.prepared())
  }
}

extension WorkflowTests {
  func testCancelledBeforeLaunchDoesNotStartCommand() throws {
    let job = Job()
    job.stop()
    let done = expectation(description: "cancelled before launch")
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    job.run(TaskSpec(executable: "/usr/bin/touch", arguments: [url.path]), capture: true) { ok, text in
      XCTAssertFalse(ok)
      XCTAssertEqual(text, "已停止")
      done.fulfill()
    }
    wait(for: [done], timeout: 2)
    XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
  }

  func testInheritedPipesAndEarlyInputCloseCompletePromptly() {
    let done = expectation(description: "child exited")
    done.expectedFulfillmentCount = 3
    let input = String(repeating: "a", count: 2 << 20)
    let specs = [
      TaskSpec(executable: "/bin/sh", arguments: ["-c", "echo captured; /bin/sleep 3 & exit 0"]),
      TaskSpec(executable: "/usr/bin/true", arguments: [], input: input),
      TaskSpec(executable: "/usr/bin/wc", arguments: ["-c"], input: input),
    ]
    for (index, spec) in specs.enumerated() {
      Job().run(spec, capture: true) { ok, text in
        XCTAssertTrue(ok, text)
        if index == 0 { XCTAssertTrue(text.contains("captured")) }
        if index == 2 { XCTAssertTrue(text.contains(String(input.count))) }
        done.fulfill()
      }
    }
    wait(for: [done], timeout: 2)
  }

  func testStopWithBlockedInputAndIgnoredTermination() {
    let done = expectation(description: "cancel blocked input once")
    done.assertForOverFulfill = true
    let job = Job()
    let spec = TaskSpec(executable: "/bin/sh", arguments: ["-c", "trap '' TERM; exec /bin/sleep 4"],
                        input: String(repeating: "x", count: 2 << 20))
    job.run(spec, capture: true) { ok, text in
      XCTAssertFalse(ok)
      XCTAssertEqual(text, "已停止")
      done.fulfill()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
      job.stop()
      job.stop()
    }
    wait(for: [done], timeout: 2)
  }
}

extension WorkflowTests {
  @MainActor func testPauseKeepsConfiguredSwitchesAcrossExportAndRestart() throws {
    let model = Model(smoke: true, previewDirectory: folder)
    model.prefs.mouse = true
    model.prefs.pin = true
    model.barPrefs.enabled = [.cpu, .gpu]
    model.barPrefs.recordEnergy = true
    model.remotePrefs.enabled = true
    model.keepAwake = true
    let original = model.prefs
    model.toggleAll()
    XCTAssertTrue(model.isPaused)
    XCTAssertFalse(model.keepAwake)
    XCTAssertTrue(model.keys.paused)
    XCTAssertEqual(model.prefs, original)
    let exported = try JSONDecoder().decode(Archive.self, from: model.exportBackup())
    XCTAssertEqual(exported.prefs, original)
    XCTAssertTrue(exported.tree.enabled)
    let storage = try isolatedStorage()
    try storage.restore(exported, keepOriginals: false)
    var migrated = original
    migrated.migrateMouse()
    XCTAssertEqual(storage.loadPreferences(), migrated)
    XCTAssertTrue(storage.loadMenu().enabled)
    var replacement = exported
    replacement.prefs.keys = true
    replacement.prefs.pin = false
    replacement.rules = [sample]
    replacement.tree.enabled = false
    try storage.restore(replacement, keepOriginals: false)
    model.applyRestoredBackup(replacement)
    XCTAssertTrue(model.isPaused)
    XCTAssertTrue(model.keys.paused)
    XCTAssertFalse(model.prefs.pin)
    XCTAssertFalse(model.tree.enabled)
    XCTAssertEqual(model.keys.rules, [sample])
    XCTAssertTrue(storage.loadPreferences().keys)
    XCTAssertFalse(storage.loadMenu().enabled)
    model.prefs.keys = false
    model.toggleAll()
    XCTAssertTrue(model.keys.paused)
    XCTAssertFalse(model.isPaused)
    XCTAssertTrue(model.keepAwake)
    XCTAssertTrue(model.prefs.mouse)
  }

  func testEmptyConfigurationAndInvalidSecondTargetPreventAccidentalOverwrite() throws {
    let storage = try isolatedStorage()
    try PrivateFiles.write(Data(), to: storage.menu)
    try PrivateFiles.write(Data(), to: file)
    XCTAssertTrue(store.readOnly)
    XCTAssertFalse(storage.loadMenu().enabled)
    XCTAssertEqual(try PrivateFiles.read(file), Data())
    XCTAssertEqual(try PrivateFiles.read(storage.menu), Data())

    // Reject an unexpected file type before attempting either replacement.
    let fm = FileManager.default
    try fm.removeItem(at: file)
    let original = folder.appending(path: "unrelated.json")
    try Data([42]).write(to: original)
    try fm.createSymbolicLink(at: file, withDestinationURL: original)
    let archive = Archive(prefs: Preferences(), tree: MenuTree(), rules: [sample])
    XCTAssertThrowsError(try storage.restore(archive, keepOriginals: true) { _, _ in
      XCTFail("Replacement started before the second target was validated")
    })
    XCTAssertEqual(try Data(contentsOf: original), Data([42]))
    XCTAssertEqual(try PrivateFiles.read(storage.menu), Data())
    XCTAssertNil(storage.defaults.object(forKey: "preferences"))
  }

  func testUnknownPreferencesAndInvalidBoundsAreNotMigratedOrOverwritten() throws {
    var future = Preferences()
    future.version = 999
    var damaged = Preferences()
    damaged.rate = -1
    for value in [future, damaged] {
      let storage = try isolatedStorage()
      let bytes = try JSONEncoder().encode(value)
      storage.defaults.set(bytes, forKey: "preferences")
      XCTAssertFalse(storage.loadPreferences().keys)
      XCTAssertTrue(storage.preferencesBlocked)
      XCTAssertThrowsError(try storage.save(Preferences()))
      XCTAssertEqual(storage.defaults.data(forKey: "preferences"), bytes)
      XCTAssertThrowsError(try Archive(prefs: value, tree: MenuTree(), rules: []).encoded())
    }
  }

  func testRestoreRechecksAvailabilityAfterConfirmation() throws {
    let storage = try isolatedStorage()
    let script = folder.appending(path: "removable.sh")
    try PrivateFiles.write(Data("echo".utf8), to: script)
    let action = Rule(name: "Drive", combo: sample.combo, kind: .shell, fromFile: true, file: script.path)
    let pending = try Archive(prefs: Preferences(), tree: MenuTree(), rules: [action]).prepared()
    XCTAssertTrue(pending.offline.isEmpty)
    try FileManager.default.removeItem(at: script)
    XCTAssertThrowsError(try storage.restore(pending.archive, keepOriginals: false))
    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: storage.menu.path))
    let next = try pending.archive.prepared()
    XCTAssertEqual(next.offline, ["Drive"])
    try storage.restore(next.archive, keepOriginals: false)
    XCTAssertFalse(try Configuration.load(file).rules[0].enabled)
  }

  func testFileModesOnUpgradeAndExportLeaveUnrelatedFilesAlone() throws {
    let fm = FileManager.default
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
    let exported = folder.appending(path: "export.json")
    try PrivateFiles.write(Data([1]), to: exported)
    func mode(_ path: URL) throws -> Int {
      try XCTUnwrap(fm.attributesOfItem(atPath: path.path)[.posixPermissions] as? Int)
    }
    XCTAssertEqual(try mode(folder), 0o755)
    XCTAssertEqual(try mode(exported), 0o600)
    try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: exported.path)
    try PrivateFiles.secure(exported, create: false)
    XCTAssertEqual(try mode(exported), 0o600)
    let unowned = folder.appending(path: "other.txt")
    try Data([2]).write(to: unowned)
    try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: unowned.path)
    let link = folder.appending(path: "link")
    try fm.createSymbolicLink(at: link, withDestinationURL: unowned)
    XCTAssertThrowsError(try PrivateFiles.secure(link, create: true))
    XCTAssertEqual(try mode(unowned), 0o644)
    XCTAssertEqual(try Data(contentsOf: unowned), Data([2]))
  }
}
