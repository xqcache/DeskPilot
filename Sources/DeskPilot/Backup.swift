import SwiftUI
import UniformTypeIdentifiers

struct Archive: Codable, Equatable {
  var version = 2
  var application: String? = "DeskPilot"
  var prefs: Preferences
  var tree: MenuTree
  var rules: [Rule]
  // Optional for v1/v2 exports written before these settings were included.
  var language: String?
  var dashboard: String?
  var extensions: String?
  func validate() throws {
    // v1 was the complete DeskPilot archive before it had an application tag.
    guard (version == 1 && application == nil) || (version == 2 && application == "DeskPilot")
    else { throw Issue(L("请选择 DeskPilot 导出的备份。")) }
    if let language, AppLanguage(rawValue: language) == nil { throw CocoaError(.fileReadCorruptFile) }
    if let dashboard, QuickLayout(dashboard).storage != dashboard { throw CocoaError(.fileReadCorruptFile) }
    if let extensions, !extensions.split(separator: " ").allSatisfy({
      FileAssociation.type(for: String($0)) != nil
    }) { throw CocoaError(.fileReadCorruptFile) }
    guard prefs.restorable, rules.count < 1000, tree.entries.count < 1000,
      Set(rules.map(\.id)).count == rules.count,
      Set(tree.entries.map(\.id)).count == tree.entries.count
    else { throw Issue(L("配置格式或数值无效。")) }
    for rule in rules {
      if let problem = Store.validate(rule, among: rules, checkAvailability: false) { throw Issue(problem) }
    }
    for item in tree.entries { try item.validate(tree.entries, checkAvailability: false) }
  }

  func encoded() throws -> Data {
    let data = try JSONEncoder().encode(self)
    try JSONDecoder().decode(Self.self, from: data).validate()
    return data
  }

  // Never silently activate a command if a removable drive comes back later.
  // Keep paths and scripts so the user can edit and re-enable them.
  func prepared() throws -> (archive: Self, offline: [String]) {
    var value = self
    value.prefs.migrateMouse()
    return try value.checkedRules()
  }

  // Recheck after the confirmation panel closes. A drive may have been
  // unplugged in the meantime. Never enable a newly unavailable rule.
  func validateConfirmed() throws {
    guard try checkedRules().archive == self else {
      throw Issue(L("可用路径已变更，请重新选择备份并确认。"))
    }
  }

  private func checkedRules() throws -> (archive: Self, offline: [String]) {
    try validate()
    var value = self
    var offline = [String]()
    @discardableResult func check(_ rule: inout Rule, name: String? = nil) -> Bool {
      guard rule.availabilityProblem != nil else { return false }
      rule.enabled = false
      offline.append(name ?? rule.name)
      return true
    }
    for i in value.rules.indices { check(&value.rules[i]) }
    for (i, item) in value.tree.entries.enumerated()
      where !item.group && item.ext == nil && item.action == nil
    {
      if check(&value.tree.entries[i].rule, name: item.name) { value.tree.entries[i].enabled = false }
    }
    if var mouse = value.prefs.mouseConfig {
      for (id, var profile) in mouse.profiles {
        for (slot, action) in profile.actions {
          if case .run(.rule(var r)) = action, check(&r) { profile.actions[slot] = .run(.rule(r)) }
        }
        mouse.profiles[id] = profile
      }
      value.prefs.mouseConfig = mouse
    }
    value.prefs.remote?.editScriptRules { check(&$0) }
    try value.validate()
    return (value, offline)
  }
}

extension Model {
  func exportBackup() throws -> Data {
    guard !storage.blocked, !keys.readOnly else { throw Issue(L("配置读取失败，已暂停写入。请在「通用」恢复备份。")) }
    if smoke { return try Archive(prefs: prefs, tree: tree, rules: keys.rules).encoded() }
    let defaults = storage.defaults
    return try Archive(prefs: prefs, tree: tree, rules: keys.rules, language: language.rawValue,
      dashboard: QuickLayout(defaults.string(forKey: "dashboard.modules") ?? "").storage,
      extensions: defaults.string(forKey: "finderExtraExtensions") ?? "").encoded()
  }

  func restoreBackup(_ archive: Archive) throws {
    guard !smoke else { return }
    try storage.restore(archive, keepOriginals: keys.readOnly)
    applyRestoredBackup(archive)
  }

  // Synchronize runtime state only after all files have been committed.
  func applyRestoredBackup(_ archive: Archive) {
    keys.paused = true
    keys.didRestore(archive.rules)
    reloadTree(archive.tree)
    prefs = archive.prefs
    keys.paused = isPaused || !prefs.keys
    if let key = archive.language, let restored = AppLanguage(rawValue: key) { language = restored }
    message = ""
  }
}
struct BackupView: View {
  @ObservedObject var model: Model
  @ObservedObject var store: Store
  @State var pending: Archive?
  @State var result = ""
  @State private var offline = [String]()
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Box {
        HStack(spacing: 14) {
          Image(systemName: "externaldrive").font(.system(size: 21)).foregroundStyle(Color.action)
            .frame(width: 36)
          Caption(title: L("DeskPilot 备份"), note: L("包含命令、脚本和路径，请妥善保管。"))
          Spacer()
          Button(L("恢复备份…")) {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
              let archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: url))
              let plan = try archive.prepared()
              offline = plan.offline
              pending = plan.archive
            } catch is DecodingError {
              result = L("请选择 DeskPilot 导出的完整备份文件。")
            } catch { result = error.localizedDescription }
          }
          Button(L("导出备份…")) {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "DeskPilot.json"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
              try PrivateFiles.write(model.exportBackup(), to: url)
              result = L("已导出")
            } catch { result = error.localizedDescription }
          }
        }.frame(minHeight: 101).buttonStyle(Pill())
      }
      Text(result.isEmpty ? L("仅可恢复 DeskPilot 导出的完整备份。") : result).foregroundStyle(Color.quiet).font(
        .system(size: 13))
    }.alert(
      L("恢复 DeskPilot 备份？"),
      isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
      presenting: pending
    ) { archive in
      Button(L("取消"), role: .cancel) {}
      Button(L("替换配置"), role: .destructive) {
        do {
          try model.restoreBackup(archive)
          result = offline.isEmpty ? L("已恢复") : L("已恢复，已停用 \(offline.count) 条路径不可用的规则。")
        } catch { result = error.localizedDescription }
      }
    } message: { a in
      let note = offline.isEmpty ? "" : "\n" + L("以下规则的路径暂不可用，将保留并停用。") + "\n" + offline.joined(separator: "、")
      Text(L("将替换现有配置，包括 \(a.rules.count) 条快捷键、\(a.tree.entries.count) 个访达节点。启用的脚本可以执行本机命令，请确认来源可信。") + note)
    }
  }
}
