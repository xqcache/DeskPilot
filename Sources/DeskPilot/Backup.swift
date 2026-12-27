import SwiftUI
import UniformTypeIdentifiers

struct Archive: Codable {
  var version = 2
  var application: String? = "DeskPilot"
  var prefs: Preferences
  var tree: MenuTree
  var rules: [Rule]
  func validate() throws {
    // v1 was the complete DeskPilot archive before it had an application tag.
    guard (version == 1 && application == nil) || (version == 2 && application == "DeskPilot")
    else { throw Issue(L("请选择 DeskPilot 导出的备份。")) }
    guard prefs.mouseConfig?.valid != false, prefs.bar?.valid != false,
      prefs.remote?.restorable != false, rules.count < 1000,
      tree.entries.count < 1000,
      Set(rules.map(\.id)).count == rules.count,
      Set(tree.entries.map(\.id)).count == tree.entries.count,
      (0...10).contains(prefs.dead), (0.5...5).contains(prefs.rate),
      (0.25...3).contains(prefs.power), (8...180).contains(prefs.speed),
      (40...650).contains(prefs.duration), (0.2...1).contains(prefs.opacity)
    else { throw Issue(L("配置格式或数值无效。")) }
    for rule in rules {
      if let problem = Store.validate(rule, among: rules) { throw Issue(problem) }
    }
    for item in tree.entries { try item.validate(tree.entries) }
  }
}
struct BackupView: View {
  @ObservedObject var model: Model
  @ObservedObject var store: Store
  @State var pending: Archive?
  @State var result = ""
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
              try archive.validate()
              pending = archive
            } catch is DecodingError {
              result = L("请选择 DeskPilot 导出的完整备份文件。")
            } catch { result = error.localizedDescription }
          }
          Button(L("导出备份…")) {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "DeskPilot.json"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
              let data = try JSONEncoder().encode(
                Archive(prefs: model.prefs, tree: model.tree, rules: store.rules))
              try data.write(to: url, options: .atomic)
              try FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: url.path)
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
        let old = model.tree
        do {
          try archive.tree.save()
          if let error = store.replace(archive.rules) {
            try old.save()
            throw Issue(error)
          }
          model.reloadTree(archive.tree)
          var p = archive.prefs
          p.migrateMouse()
          model.prefs = p
          result = L("已恢复")
        } catch { result = error.localizedDescription }
      }
    } message: { a in
      Text(L("将替换现有配置，包括 \(a.rules.count) 条快捷键、\(a.tree.entries.count) 个访达节点。启用的脚本可以执行本机命令，请确认来源可信。"))
    }
  }
}
