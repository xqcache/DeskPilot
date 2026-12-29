import AppKit
import Carbon.HIToolbox

enum Builtin: String, Codable, CaseIterable {
  case pin = "置顶当前窗口"
  case unpin = "取消所有置顶"
  case smooth = "切换平滑滚动"
  case up = "提高亮度"
  case down = "降低亮度"
  case mute = "切换静音"
  case quick = "打开快捷面板"
}
enum Kind: String, Codable, CaseIterable {
  case app, shell, appleScript, builtin
  var title: String {
    switch self {
    case .builtin: return L("内部动作")
    case .app: return L("打开应用")
    case .shell: return L("Shell 命令")
    case .appleScript: return "AppleScript"
    }
  }
  var icon: String {
    switch self {
    case .builtin: return "switch.2"
    case .app: return "app"
    case .shell: return "terminal"
    case .appleScript: return "applescript"
    }
  }
}
enum Behavior: String, Codable, CaseIterable {
  case activate, newWindow, toggle
  var title: String {
    switch self {
    case .activate: return L("启动或激活")
    case .newWindow: return L("每次新建窗口")
    case .toggle: return L("显示或隐藏")
    }
  }
}
struct Combo: Codable, Hashable {
  var code: UInt32
  var modifiers: UInt32
  static let cmd = UInt32(cmdKey), ctrl = UInt32(controlKey), opt = UInt32(optionKey),
    shift = UInt32(shiftKey)
  static let mask = cmd | ctrl | opt | shift
  var valid: Bool {
    code < 128 && modifiers & Self.mask == modifiers
      && modifiers & (Self.cmd | Self.ctrl | Self.opt) != 0
  }
  init(_ code: Int, _ mods: UInt32) {
    self.code = UInt32(code)
    modifiers = mods
  }
  init(event: NSEvent) {
    let f = event.modifierFlags
    self.init(
      Int(event.keyCode),
      (f.contains(.command) ? Self.cmd : 0) | (f.contains(.option) ? Self.opt : 0)
        | (f.contains(.control) ? Self.ctrl : 0) | (f.contains(.shift) ? Self.shift : 0))
  }
  var label: String {
    let prefix = [(Self.ctrl, "⌃"), (Self.opt, "⌥"), (Self.shift, "⇧"), (Self.cmd, "⌘")].map {
      modifiers & $0.0 != 0 ? $0.1 : ""
    }.joined()
    let special: [UInt32: String] = [
      63: "fn", 54: L("右 ⌘"), 55: L("左 ⌘"), 58: L("左 ⌥"), 61: L("右 ⌥"), 36: "↩", 48: "⇥", 49: L("空格"), 51: "⌫",
      53: "⎋", 76: "⌤", 115: "Home", 116: "PgUp", 117: "⌦",
      119: "End", 121: "PgDn", 123: "←", 124: "→", 125: "↓", 126: "↑",
    ]
    let fn: [UInt32] = [
      122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]
    if let k = special[code] { return prefix + k }
    if let i = fn.firstIndex(of: code) { return prefix + "F\(i+1)" }
    let us = Array("ASDFHGZXCV BQWERYT123465=97-80]OU[IP LJ'K;\\,/NM.   `")
    let index = Int(code)
    if index < us.count, us[index] != " " { return prefix + String(us[index]) }
    return prefix + "Key \(code)"
  }
}

struct Rule: Identifiable, Equatable, Codable {
  var id = UUID()
  var name = ""
  var combo: Combo?
  var enabled = true
  var kind: Kind = .app
  var appID = ""
  var appPath = ""
  var behavior: Behavior = .activate
  var script = ""
  var fromFile = false
  var file = ""
  var shell = "/bin/zsh"
  var directory = "~"
  var startup = true
  var terminal = false
  var customWindow = ""
  var builtin: Builtin?
  var displayName: String {
    if (isTerminal && name == "打开终端") || (isFinder && name == "打开访达") { return name.uiText }
    return name
  }
  var isTerminal: Bool { appID == "com.apple.Terminal" }
  var isFinder: Bool { appID == "com.apple.finder" }
  var needsCustom: Bool { kind == .app && behavior == .newWindow && !isTerminal && !isFinder }
  var summary: String {
    switch kind {
    case .builtin: return (builtin ?? .pin).rawValue.uiText
    case .app: return behavior.title
    case .shell: return terminal ? L("终端窗口") : L("后台执行")
    case .appleScript: return fromFile ? L("脚本文件") : "AppleScript"
    }
  }
  var appURL: URL? {
    if !appPath.isEmpty, FileManager.default.fileExists(atPath: appPath),
      Bundle(path: appPath)?.bundleIdentifier == appID
    {
      return URL(fileURLWithPath: appPath)
    }
    return NSWorkspace.shared.urlForApplication(withBundleIdentifier: appID)
  }
  // Stored definitions may point to a currently unmounted volume. Keep syntax
  // validation independent from the checks needed to run a command now.
  var definitionProblem: String? {
    switch kind {
    case .builtin: return nil
    case .app:
      guard !appID.isEmpty else { return L("请选择应用程序。") }
      if needsCustom && customWindow.trimmed.isEmpty { return L("请填写该应用的新建窗口脚本。") }
    case .shell, .appleScript:
      if fromFile {
        guard file.expanded.hasPrefix("/"), !file.contains("\0")
        else { return L("请选择可读取的脚本文件，或填写绝对路径。") }
      }
      if !fromFile && script.trimmed.isEmpty { return L("请填写命令或脚本。") }
      if kind == .shell {
        if !["/bin/zsh", "/bin/bash", "/bin/sh"].contains(shell) { return L("请选择 Shell。") }
        if !directory.expanded.hasPrefix("/") || directory.contains("\0") {
          return L("工作目录不存在。")
        }
      }
    }
    return nil
  }
  var availabilityProblem: String? {
    guard kind == .shell || kind == .appleScript else { return nil }
    var folder: ObjCBool = false
    if fromFile && (!FileManager.default.fileExists(atPath: file.expanded, isDirectory: &folder)
      || folder.boolValue || !FileManager.default.isReadableFile(atPath: file.expanded)) {
      return L("请选择可读取的脚本文件，或填写绝对路径。")
    }
    if kind == .shell && (!FileManager.default.fileExists(atPath: directory.expanded, isDirectory: &folder)
      || !folder.boolValue) { return L("工作目录不存在。") }
    return nil
  }
  var problem: String? { definitionProblem ?? availabilityProblem }
  static func defaults() -> [Rule] {
    [
      Rule(
        name: "打开终端", combo: Combo(kVK_ANSI_T, Combo.ctrl | Combo.opt | Combo.cmd),
        appID: "com.apple.Terminal", appPath: "/System/Applications/Utilities/Terminal.app",
        behavior: .newWindow),
      Rule(
        name: "打开访达", combo: Combo(kVK_ANSI_E, Combo.ctrl | Combo.cmd),
        appID: "com.apple.finder", appPath: "/System/Library/CoreServices/Finder.app",
        behavior: .newWindow),
    ]
  }
}
extension String {
  var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
  var expanded: String { (self as NSString).expandingTildeInPath }
  var quoted: String { "'" + replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
struct Configuration: Codable {
  var version = 1
  var rules: [Rule]
  static var url: URL { URL.applicationSupportDirectory.appending(path: "DeskPilot/rules.json") }
  static func load(_ url: URL = url) throws -> Configuration {
    guard let data = try PrivateFiles.read(url) else {
      let c = Configuration(rules: Rule.defaults())
      try c.save(url)
      return c
    }
    let c = try JSONDecoder().decode(Configuration.self, from: data)
    guard c.version == 1, Set(c.rules.map(\.id)).count == c.rules.count else {
      throw CocoaError(.fileReadCorruptFile)
    }
    return c
  }
  func encoded() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(self)
  }
  func save(_ url: URL = url) throws {
    try PrivateFiles.write(encoded(), to: url)
  }
}
