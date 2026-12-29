import AppKit
import ServiceManagement

final class Store: ObservableObject {
  @Published private(set) var rules: [Rule] = []
  @Published var errors: [UUID: String] = [:]
  @Published var message = ""
  @Published var paused = false { didSet { reconcile() } }
  @Published var login = SMAppService.mainApp.status
  @Published var recording = false { didSet { reconcile() } }
  private(set) var readOnly = false
  private let keys: KeyRegistry
  private let file: URL
  private var observers: [NSObjectProtocol] = []
  let runner = Runner()
  init(file: URL = Configuration.url, keys: KeyRegistry = HotKeys(), paused: Bool = false) {
    self.paused = paused
    self.file = file
    self.keys = keys
    do {
      if file == Configuration.url { try PrivateFiles.secure(file, create: false) }
      rules = try Configuration.load(file).rules
    } catch {
      readOnly = true
      message = L("配置读取失败，已保留原文件。\(error.localizedDescription)")
    }
    keys.pressed = { [weak self] key in
      guard let self, !self.paused, !self.recording,
        let rule = self.rules.first(where: { $0.enabled && $0.combo == key })
      else { return }
      self.runner.perform(rule)
    }
    reconcile()
    let nc = NSWorkspace.shared.notificationCenter
    for note in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
      observers.append(
        nc.addObserver(forName: note, object: nil, queue: .main) { [weak self] _ in
          self?.keys.releaseHeld()
          self?.reconcile()
        })
    }
  }
  deinit {
    for token in observers { NSWorkspace.shared.notificationCenter.removeObserver(token) }
  }
  func startLoginOnce() {
    let key = "didConfigureLogin"
    guard !UserDefaults.standard.bool(forKey: key) else { return }
    if login != .enabled { changeLogin(true) }
    if login == .enabled || login == .requiresApproval {
      UserDefaults.standard.set(true, forKey: key)
    }
  }
  func changeLogin(_ on: Bool) {
    do {
      if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
      message = ""
      UserDefaults.standard.set(true, forKey: "didConfigureLogin")
    } catch { message = L("登录项设置失败：\(error.localizedDescription)") }
    login = SMAppService.mainApp.status
  }
  func refreshLogin() { login = SMAppService.mainApp.status }
  func reconcile() {
    if paused || recording {
      keys.retainOnly([])
      return
    }
    var used = Set<Combo>()
    var issues: [UUID: String] = [:]
    for rule in rules where rule.enabled {
      guard let combo = rule.combo, used.insert(combo).inserted else {
        issues[rule.id] = L("快捷键为空或重复")
        continue
      }
      if let problem = keys.acquire(combo) { issues[rule.id] = problem }
    }
    keys.retainOnly(used)
    errors = issues
  }
  static func validate(_ rule: Rule, among existing: [Rule], checkAvailability: Bool = true) -> String? {
    if rule.name.trimmed.isEmpty { return L("请输入名称。") }
    guard let combo = rule.combo, combo.valid else { return L("请录制带有 ⌘、⌥ 或 ⌃ 的组合键。") }
    if let conflict = existing.first(where: {
      $0.id != rule.id && $0.combo == combo && $0.enabled && rule.enabled
    }) {
      return L("此组合键已分配给“\(conflict.name)”。")
    }
    return checkAvailability && rule.enabled ? rule.problem : rule.definitionProblem
  }
  func save(_ rule: Rule) -> String? {
    if let error = Self.validate(rule, among: rules) { return error }
    if rule.enabled, let combo = rule.combo, !paused, let error = keys.acquire(combo) {
      return error
    }
    var updated = rules
    if let idx = updated.firstIndex(where: { $0.id == rule.id }) {
      updated[idx] = rule
    } else {
      updated.append(rule)
    }
    return commit(updated)
  }
  func delete(_ rule: Rule) -> String? { commit(rules.filter { $0.id != rule.id }) }
  // Only the confirmed restore transaction may lift the read-only state.
  func didRestore(_ items: [Rule]) {
    readOnly = false
    message = ""
    rules = items
    reconcile()
  }
  func replace(_ items: [Rule]) -> String? { commit(items) }
  private func commit(_ updated: [Rule]) -> String? {
    defer { reconcile() }
    guard !readOnly else { return L("配置只读，无法保存。") }
    do {
      try Configuration(rules: updated).save(file)
      rules = updated
      return nil
    } catch { return error.localizedDescription }
  }
}
