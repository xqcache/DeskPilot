import AppKit
import CoreServices
import FinderSync
import Foundation

/// The election belongs to an identifier. The selected bundle can be a different
/// build, so never present an election by itself as a successful menu request.
enum FinderRegistration: Equatable {
  case unknown, missing, otherCopy
  case current(Bool?)

  static let identifier = "local.xqliang.DeskPilot.FinderHost.Menu"
  static let hostIdentifier = "local.xqliang.DeskPilot.FinderHost"
  static var bundledURL: URL? {
    Bundle.main.bundleURL.appendingPathComponent(
      "Contents/Library/LoginItems/DeskPilotFinder.app/Contents/PlugIns/DeskFinder.appex")
  }
  static func parse(_ report: String, expected: URL) -> Self {
    guard
      let line = report.split(whereSeparator: \.isNewline).map({
        $0.trimmingCharacters(in: .whitespaces)
      })
      .first(where: {
        $0.components(separatedBy: .whitespaces).contains(where: {
          $0 == identifier || $0.hasPrefix(identifier + "(")
        })
      })
    else {
      let text = report.trimmingCharacters(in: .whitespacesAndNewlines)
      return text.isEmpty || text == "(no matches)" || text == "(0 plug-ins)" ? .missing : .unknown
    }
    let choice: Bool? = line.first == "+" ? true : line.first == "-" ? false : nil
    guard let slash = line.firstIndex(of: "/"),
      let suffix = line.range(of: ".appex", options: .backwards), slash < suffix.lowerBound
    else { return .unknown }
    let path = String(line[slash..<suffix.upperBound])
    let found = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
    return found.path == expected.resolvingSymlinksInPath().standardizedFileURL.path
      ? .current(choice) : .otherCopy
  }
  func enabled(system: Bool) -> Bool {
    switch self {
    case .missing, .otherCopy: return false
    case .unknown: return system
    case .current(let choice): return choice ?? system
    }
  }
  var problem: String? {
    switch self {
    case .missing: return L("系统尚未注册当前访达扩展")
    case .otherCopy: return L("系统选中了另一份 DeskPilot 访达扩展")
    default: return nil
    }
  }
  private static func tool(_ arguments: [String]) -> String? {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
    proc.arguments = arguments
    let output = Pipe()
    proc.standardOutput = output
    proc.standardError = FileHandle.nullDevice
    do { try proc.run() } catch { return nil }
    let timeout = DispatchWorkItem { if proc.isRunning { proc.terminate() } }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4, execute: timeout)
    defer { timeout.cancel() }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    return proc.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
  }
  // A bundle replacement can briefly remove the registration. Recheck before
  // adding this copy and never change an election or remove another build.
  static func resolve(
    expected: URL, register: Bool, repairMissing: Bool,
    run: ([String]) -> String?, pause: () -> Void
  ) -> Self {
    func query() -> Self {
      guard let report = run(["-m", "-v", "-i", identifier]) else { return .unknown }
      return parse(report, expected: expected)
    }
    if !register {
      let first = query()
      if case .current = first { return first }
      pause()
      let second = query()
      guard repairMissing, first == .missing, second == .missing else { return second }
    }
    guard run(["-a", expected.path]) != nil else { return query() }
    pause()
    let result = query()
    if case .current = result { return result }
    pause()
    return query()
  }
  static func read(register: Bool, repairMissing: Bool) -> Self {
    guard let expected = bundledURL, Bundle(url: expected)?.bundleIdentifier == identifier,
      FileManager.default.isExecutableFile(
        atPath: expected.appendingPathComponent("Contents/MacOS/DeskFinder").path)
    else { return .missing }
    // Finder Sync must be registered against its own icon-bearing app. Register
    // the nested host with Launch Services without launching it or creating a login item.
    let host = expected.deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    guard Bundle(url: host)?.bundleIdentifier == hostIdentifier else { return .missing }
    if register || (repairMissing && parse(tool(["-m", "-v", "-i", identifier]) ?? "", expected: expected) == .missing) {
      _ = LSRegisterURL(host as CFURL, true)
    }
    return resolve(
      expected: expected, register: register, repairMissing: repairMissing,
      run: tool, pause: { Thread.sleep(forTimeInterval: 0.35) })
  }
}

extension Model {
  func refreshFinder(register: Bool = false, openSettings: Bool = false) {
    guard !smoke else { return }
    guard !finderBusy else {
      finderRefreshPending = true
      return
    }
    finderBusy = true
    let repairMissing = finderRegistration != .missing
    if register { finderNotice = "" }
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let state = FinderRegistration.read(register: register, repairMissing: repairMissing)
      let activity = FinderReceipt.load()
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.finderRegistration = state
        self.extensionOn = state.enabled(system: FIFinderSyncController.isExtensionEnabled)
        self.finderReceipt = activity
        self.finderBusy = false
        if register {
          self.finderNotice =
            state.problem
            ?? (self.extensionOn
              ? L("当前扩展已开启。")
              : state == .unknown ? L("暂时无法确认注册状态，请重新检查。") : L("已注册，请在系统设置中开启「DeskPilot 访达增强」。"))
        } else if self.extensionOn {
          self.finderNotice = ""
        }
        if openSettings, case .current = state, NSApp.isActive {
          FIFinderSyncController.showExtensionManagementInterface()
        }
        if self.finderRefreshPending {
          self.finderRefreshPending = false
          self.refreshFinder()
        }
      }
    }
  }
  var finderUnconfirmed: Bool { finderRegistration == .unknown && !extensionOn }
  var finderProblem: String? {
    if finderUnconfirmed { return finderBusy ? nil : L("暂时无法确认访达扩展状态，请重新检查") }
    if let problem = finderRegistration.problem { return problem }
    if !extensionOn { return L("请在系统设置的「访达」扩展中启用 DeskPilot 访达增强") }
    if finderReceipt?.failed == true { return L("访达扩展无法读取菜单配置，请检查访达增强中的菜单设置") }
    return nil
  }
  var finderNote: String {
    if finderUnconfirmed { return finderBusy ? L("正在检查访达扩展…") : L("无法读取注册信息，请重新检查") }
    if let problem = finderRegistration.problem { return problem }
    if !extensionOn { return L("通用 › 登录项与扩展 › 访达 › DeskPilot 访达增强") }
    if !tree.enabled { return L("扩展已开启，请在「访达增强」中打开模块开关") }
    if tree.entries.isEmpty || !SceneKind.allCases.contains(where: { !tree.visible($0).isEmpty }) {
      return L("当前没有启用的菜单项，请在「访达增强」中添加或开启")
    }
    guard let receipt = finderReceipt else { return L("尚未收到扩展请求。请在本地文件夹空白处右键后再检查") }
    if receipt.failed { return L("扩展读取菜单失败，请检查菜单配置") }
    if let date = receipt.lastMenu {
      return L("上次响应右键菜单  ") + date.formatted(date: .abbreviated, time: .standard)
    }
    return L("扩展已连接，等待访达请求右键菜单")
  }
}
