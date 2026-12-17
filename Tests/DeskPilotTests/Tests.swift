import XCTest

@testable import DeskPilot

final class RulesTests: XCTestCase {
  func testKeys() {
    XCTAssertEqual(Rule.defaults().map { $0.combo?.label }, ["⌃⌥⌘T", "⌃⌘E"])
    XCTAssertTrue(Rule.defaults().allSatisfy { $0.behavior == .newWindow })
    XCTAssertFalse(Combo(8, Combo.shift).valid)
    XCTAssertEqual(Combo(9, Combo.cmd).label, "⌘V")
  }
  func testConflict() {
    var copy = Rule.defaults()[0]
    let existing = [copy]
    XCTAssertNil(Store.validate(copy, among: existing))
    copy.id = UUID()
    XCTAssertNotNil(Store.validate(copy, among: existing))
    copy.enabled = false
    XCTAssertNil(Store.validate(copy, among: existing))
  }
  func testConfig() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "sample.json")
    var c = try Configuration.load(file)
    XCTAssertEqual(c.rules.count, 2)
    c.rules.append(Rule(name: "示例", kind: .appleScript, script: "return 42"))
    try c.save(file)
    XCTAssertEqual(try Configuration.load(file).rules, c.rules)
    try Data("bad data".utf8).write(to: file)
    XCTAssertThrowsError(try Configuration.load(file))
    XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "bad data")
  }
  func testHighlight() {
    let s = "tell application \"Finder -- if\" -- end tell\n  (* tell\n end *)\nactivate\nend tell"
    let spans = ScriptSyntax.appleScript.spans(s)
    let words = spans.filter { $0.1 == .keyword }.map { (s as NSString).substring(with: $0.0) }
    XCTAssertEqual(words, ["tell", "application", "activate", "end", "tell"])
    XCTAssertEqual(spans.filter { $0.1 == .comment }.count, 2)
    XCTAssertEqual(spans.filter { $0.1 == .literal }.count, 1)
  }
  func testEscapedStringsAndUnicode() {
    let s = "🌙 DISPLAY dialog \"中文 \\\"tell\\\"\" # return"
    let spans = ScriptSyntax.appleScript.spans(s)
    XCTAssertEqual(
      spans.map { (s as NSString).substring(with: $0.0) },
      ["DISPLAY", "dialog", "\"中文 \\\"tell\\\"\"", "# return"])
    XCTAssertTrue(ScriptSyntax.appleScript.spans(String(repeating: "a", count: 100001)).isEmpty)
  }
  func testShellFile() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "测试 ' \(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let script = folder.appending(path: "带 空格' $1.zsh")
    try "printf '%s' 'OK'".write(to: script, atomically: true, encoding: .utf8)
    let r = Rule(
      kind: .shell, fromFile: true, file: script.path, directory: folder.path, startup: false)
    XCTAssertNil(r.problem)
    check(.shell(r), expected: "OK")
  }
  func testAppleScript() { check(.apple("return \"你好 KeyPilot\""), expected: "你好 KeyPilot") }
  func testShellEnvironment() {
    let r = Rule(kind: .shell, script: "command -v clang")
    XCTAssertTrue(TaskSpec.shell(r).arguments.contains("-lic"))
    check(.shell(r), expected: "/usr/bin/clang")
  }
  func testTerminalEscaping() {
    var r = Rule(kind: .shell, script: "echo '你好' && echo \"$HOME\"", terminal: true)
    let t = TaskSpec.shell(r)
    XCTAssertEqual(t.executable, "/usr/bin/osascript")
    XCTAssertFalse(t.input!.contains(r.script))
    XCTAssertTrue(t.arguments.last!.contains("你好"))
    r.directory = "/nonexistent/KeyPilot"
    XCTAssertNotNil(r.problem)
  }
  private func check(_ spec: TaskSpec, expected: String) {
    let e = expectation(description: "Run")
    Job().run(spec, capture: true) { ok, text in
      XCTAssertTrue(ok, text)
      XCTAssertTrue(text.contains(expected), text)
      e.fulfill()
    }
    wait(for: [e], timeout: 15)
  }
}

extension ScriptSyntax {
  fileprivate func spans(_ source: String) -> [(NSRange, Token)] {
    var spans: [(NSRange, Token)] = []
    scan(source) { spans.append(($0, $1)) }
    return spans
  }
}

extension RulesTests {
  func testShellHighlight() {
    let s =
      "export NAME='中文 # done'\nif test $HOME; then echo \"# if\"; fi # echo $VAR\nprintf %s $1 foo#suffix"
    let parts = ScriptSyntax.shell.spans(s)
    XCTAssertEqual(
      parts.map { (s as NSString).substring(with: $0.0) },
      [
        "export", "'中文 # done'", "if", "test", "$HOME", "then", "echo", "\"# if\"", "fi",
        "# echo $VAR", "printf", "$1",
      ])
    XCTAssertEqual(
      parts.map { $0.1 },
      [
        .keyword, .literal, .keyword, .keyword, .variable, .keyword, .keyword, .literal, .keyword,
        .comment, .keyword, .variable,
      ])
  }
  func testHighlightBudget() {
    for language in [ScriptSyntax.shell, .appleScript] {
      XCTAssertTrue(language.spans(String(repeating: "if ", count: 6000)).isEmpty)
      XCTAssertEqual(
        language.spans(String(repeating: "if ", count: 3000)).count, ScriptSyntax.tokenLimit)
    }
  }
}
