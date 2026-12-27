import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct RuleImage: View {
  let rule: Rule
  let size: CGFloat
  var body: some View {
    if rule.kind == .app, let url = rule.appURL {
      Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(
        width: size, height: size)
    } else {
      Image(systemName: rule.kind.icon).font(.system(size: size * 0.48, weight: .medium))
        .foregroundStyle(.white)
        .frame(width: size, height: size).background(
          (rule.kind == .appleScript ? Color.indigo : Color.teal).gradient,
          in: RoundedRectangle(cornerRadius: size * 0.24))
    }
  }
}

struct EditSession: Identifiable {
  let id = UUID()
  var item: MenuEntry
  var finder: Bool = true
}
struct Editor: View {
  @ObservedObject var store: Store
  @ObservedObject var runner: Runner
  @ObservedObject var model: Model
  @StateObject private var editor = RuleEditor()
  @State var item: MenuEntry
  let finder: Bool
  var actionSave: ((Rule) -> Void)? = nil
  var actionPage: Page = .keys
  @Environment(\.dismiss) var dismiss
  @State private var warning = ""
  @State private var monitor: Any?
  @State private var active = false
  @State private var scenario = SceneKind.background
  private var title: String {
    if actionSave != nil { return L("\(actionPage.rawValue.uiText)动作") }
    let newItem = item.name.trimmed.isEmpty
    if item.group { return newItem ? L("新建菜单分组") : L("编辑菜单分组") }
    if finder { return newItem ? L("添加菜单项") : L("编辑菜单项") }
    return newItem ? L("新增快捷键") : L("编辑快捷键")
  }
  private var desiredHeight: CGFloat {
    if item.group { return 350 }
    if item.action == .copyPath { return menuDraft.usesSystemIcon ? 448 : 402 }
    if item.ext != nil { return menuDraft.usesSystemIcon ? 552 : 506 }
    switch editor.draft.kind {
    case .app: return finder ? 524 : editor.draft.needsCustom ? 605 : 462
    case .builtin: return 404
    case .appleScript: return finder ? 610 : 525
    case .shell: return finder ? 676 : 633
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 13) {
        PageIcon(page: actionSave != nil ? actionPage : finder ? .finder : .keys, size: 30)
        Text(title).font(.system(size: 18, weight: .semibold))
        Spacer()
        if actionSave == nil {
          Text(L("启用")).font(.system(size: 13)).foregroundStyle(Color.quiet)
          Toggle(L("启用"), isOn: $editor.draft.enabled).toggleStyle(PilotSwitch(small: true))
        }
      }.frame(height: 72).padding(.horizontal, 30)
      Hairline()
      ScrollView {
        VStack(alignment: .leading, spacing: finder ? 12 : 15) {
          if finder {
            menuForm
          } else if actionSave != nil {
            row(L("名称")) { TextField(L("动作名称"), text: displayedName) }
          } else {
            general
          }
          if !item.group && item.ext == nil && item.action == nil { actions }
        }.padding(.horizontal, 30).padding(.vertical, 20)
          .textFieldStyle(.roundedBorder).controlSize(.large).buttonStyle(Pill())
      }
      Hairline()
      if !warning.isEmpty {
        ScrollView {
          Text(warning).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.orange).font(.callout).padding(.horizontal, 30)
        }
        .frame(height: warning.contains("\n") ? 60 : 32).padding(.top, 7)
      }
      if !runner.output.isEmpty && !finder {
        ScrollView {
          Text(runner.output).textSelection(.enabled).monospaced().frame(
            maxWidth: .infinity, alignment: .leading)
        }.frame(height: 58).padding(.horizontal)
      }
      HStack {
        if finder && !item.group {
          Choice(L("测试场景"), $scenario, SceneKind.allCases, width: 118) { $0.rawValue.uiText }
          Button(L("预览参数")) {
            var copy = item
            copy.rule = editor.draft
            warning =
              (item.scenes.contains(scenario)
                ? L("仅预览，不执行动作。\n") + copy.describe(scenario) : L("此场景未勾选。"))
          }
        }
        if !finder {
          if runner.jobs[editor.draft.id] != nil {
            Button(L("停止")) { runner.stop(editor.draft.id) }
          } else {
            Button(L("测试运行"), systemImage: "play") { runner.perform(editor.draft, test: true) }
              .disabled(store.recording)
          }
        }
        Spacer()
        Button(L("取消")) {
          stopRecording()
          dismiss()
        }.keyboardShortcut(.cancelAction)
        Button(L("保存")) { save() }.buttonStyle(Pill(primary: true)).keyboardShortcut(.defaultAction)
          .disabled(
            store.recording || !active)
      }.buttonStyle(Pill()).padding(.horizontal, 30).frame(height: 68)
    }.font(.system(size: 14)).foregroundStyle(Color.textInk).background(Color.paper).tint(
      Color.action
    )
    .frame(
      width: 620,
      height: min(
        desiredHeight + (finder ? 48 : 0) + (!warning.isEmpty || !runner.output.isEmpty ? 65 : 0),
        max(360, (NSScreen.main?.visibleFrame.height ?? 780) - 90))
    )
    .onAppear {
      var r = item.rule
      if finder {
        if item.action == .copyPath { scenario = SceneKind.allCases.first(where: item.scenes.contains) ?? .file }
        r.name = item.name
        r.enabled = item.enabled
      }
      editor.select(r, in: store.rules)
      runner.clearTest()
      active = true
    }
    .onDisappear { stopRecording() }
  }
  private var actionType: Binding<String> {
    Binding(
      get: { item.action?.rawValue ?? (item.ext == nil ? editor.draft.kind.rawValue : "file") },
      set: { value in
        item.action = FinderAction(rawValue: value)
        if item.action == .copyPath {
          item.ext = nil
          item.directories = false
          if item.scenes == Set(SceneKind.allCases) { item.scenes = MenuEntry.copyPath.scenes }
          if editor.draft.name.isEmpty { editor.draft.name = MenuEntry.copyPath.name }
          scenario = SceneKind.allCases.first(where: item.scenes.contains) ?? .file
        } else if let k = Kind(rawValue: value) {
          item.ext = nil
          editor.draft.kind = k
        } else {
          item.ext = "txt"
          if editor.draft.name.isEmpty { editor.draft.name = MenuEntry.title("txt") }
        }
      })
  }
  private var fileFormat: Binding<String> {
    Binding(
      get: { item.ext ?? "txt" },
      set: { value in
        if editor.draft.name == MenuEntry.title(item.ext ?? "") {
          editor.draft.name = MenuEntry.title(value)
        }
        item.ext = value
      })
  }
  var menuDraft: MenuEntry {
    var draft = item
    draft.rule = editor.draft
    return draft
  }
  // Show a localized default without writing its translated form back to disk.
  private var displayedName: Binding<String> {
    Binding(get: {
      guard finder else { return editor.draft.displayName }
      var entry = menuDraft
      entry.name = editor.draft.name
      return entry.displayName
    }, set: { editor.draft.name = $0 })
  }
  @ViewBuilder var menuForm: some View {
    row(L("名称")) { TextField(L("菜单名称"), text: displayedName) }
    row(L("菜单图标")) { MenuIconPicker(selection: $item.customIcon, draft: menuDraft) }
    if menuDraft.usesSystemIcon {
      row(L("图标背景")) {
        SymbolBackgroundPicker(
          selection: Binding(
            get: { item.customIcon?.background },
            set: { color in
              guard menuDraft.usesSystemIcon, color != item.customIcon?.background else { return }
              item.customIcon = .symbol(menuDraft.icon, background: color)
            }))
      }
    }
    if !item.group {
      row(L("所属菜单")) {
        let groups = model.tree.entries.filter(\.group)
        Choice(L("所属菜单"), $item.parent, [nil] + groups.map { Optional($0.id) }, width: nil) { id in
          groups.first(where: { $0.id == id })?.displayName ?? L("一级菜单")
        }
      }
    }
    row(L("显示位置")) {
      HStack {
        ForEach(SceneKind.allCases, id: \.self) { k in
          Toggle(
            k.rawValue.uiText,
            isOn: Binding(
              get: { item.scenes.contains(k) },
              set: { on in if on { item.scenes.insert(k) } else { item.scenes.remove(k) } })
          ).toggleStyle(.checkbox).frame(maxWidth: .infinity, alignment: .leading)
        }
      }.controlSize(.regular)
    }
    if item.group {
      Text(L("保存后可在分组下添加菜单项或文件类型。")).font(.callout).foregroundStyle(Color.quiet).padding(.leading, 114)
    } else {
      row(L("动作类型")) {
        Picker(L("动作类型"), selection: actionType) {
          ForEach(Kind.allCases.filter { $0 != .builtin }, id: \.self) {
            Text($0.title).tag($0.rawValue)
          }
          Text(L("创建文件")).tag("file")
          Text(L("复制路径")).tag(FinderAction.copyPath.rawValue)
        }.pickerStyle(.segmented).labelsHidden()
      }
      if item.action == .copyPath {
        Text(L("复制完整路径。含空格的路径加双引号，多选时每行一条。"))
          .font(.callout).foregroundStyle(Color.quiet).padding(.leading, 114)
      } else if let ext = item.ext {
        row(L("文件类型")) {
          FileFormatPicker(selection: fileFormat)
        }
        row(L("默认文件名")) {
          HStack {
            TextField(L("文件名"), text: $item.base)
            Text("." + ext).foregroundStyle(Color.quiet)
          }
        }
        Text(
          model.access
            ? L("同名时自动编号。创建单个文件后选中文件名，保留扩展名。")
            : L("同名时自动编号。开启「辅助功能」后可自动进入重命名。")
        ).font(.callout).foregroundStyle(Color.quiet).padding(.leading, 114)
      } else {
        row(L("传入路径")) {
          Picker(L("传入路径"), selection: $item.directories) {
            Text(L("所选项目本身")).tag(false)
            Text(L("文件所在目录")).tag(true)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 290)
        }
        if editor.draft.kind == .shell {
          Toggle(L("工作目录跟随右键位置"), isOn: $item.follow).toggleStyle(.checkbox).controlSize(.regular)
        }
      }
    }
  }
  func save() {
    stopRecording()
    editor.draft.name = editor.draft.name.trimmed
    if let actionSave {
      guard !editor.draft.name.isEmpty else {
        warning = L("请输入动作名称。")
        return
      }
      if let problem = editor.draft.problem {
        warning = problem
        return
      }
      editor.draft.enabled = true
      editor.draft.combo = nil
      actionSave(editor.draft)
      dismiss()
      return
    }
    if finder {
      item.rule = editor.draft
      item.enabled = item.rule.enabled
      item.name = item.rule.name
      item.rule.behavior = .activate
      if item.follow { item.rule.directory = "~" }
      do { try item.validate(model.tree.entries) } catch {
        warning = error.localizedDescription
        return
      }
      model.commit { tree in
        if let i = tree.entries.firstIndex(where: { $0.id == item.id }),
          tree.entries[i].parent == item.parent
        {
          tree.entries[i] = item
        } else {
          tree.entries.removeAll { $0.id == item.id }
          tree.entries.append(item)
        }
      }
      if !model.message.isEmpty {
        warning = model.message
        return
      }
    } else if let error = store.save(editor.draft) {
      warning = error
      return
    }
    dismiss()
  }
  func row<C: View>(_ label: String, @ViewBuilder content: () -> C) -> some View {
    HStack(spacing: 12) {
      Text(label).frame(width: 102, alignment: .leading)
      content().frame(maxWidth: .infinity, alignment: .leading)
    }.frame(minHeight: 34)
  }
  @ViewBuilder var general: some View {
    row(L("名称")) { TextField(L("例如，打开终端"), text: displayedName) }
    row(L("组合键")) {
      HStack {
        if store.recording {
          Text(L("按下组合键…")).foregroundStyle(Color.textInk)
        } else if let combo = editor.draft.combo {
          KeyCaps(combo: combo)
        } else {
          Text(L("尚未录制")).foregroundStyle(Color.quiet)
        }
        Spacer()
        Button(
          store.recording ? L("Esc 取消") : editor.draft.combo == nil ? L("录制快捷键") : L("重新录制"),
          systemImage: "keyboard"
        ) {
          if store.recording { stopRecording() } else { record() }
        }
      }
    }
    row(L("动作类型")) {
      Picker(L("动作类型"), selection: $editor.draft.kind) {
        ForEach(Kind.allCases, id: \.self) { Text($0.title).tag($0) }
      }.labelsHidden().pickerStyle(.segmented)
    }
  }
  @ViewBuilder var actions: some View {
    switch editor.draft.kind {
    case .builtin:
      row(L("内部动作")) {
        Choice(
          L("内部动作"),
          Binding(get: { editor.draft.builtin ?? .pin }, set: { editor.draft.builtin = $0 }),
          Builtin.allCases, width: nil
        ) { $0.rawValue.uiText }
      }
    case .app:
      row(L("应用")) {
        HStack {
          if let url = editor.draft.appURL {
            RuleImage(rule: editor.draft, size: 37)
            Text(FileManager.default.displayName(atPath: url.path)).lineLimit(1).truncationMode(
              .middle
            ).help(url.path)
          } else {
            Text(L("未选择")).foregroundStyle(Color.quiet)
          }
          Spacer()
          Button(L("选择应用…")) { chooseApp() }
        }
      }
      if !finder {
        row(L("已在运行时")) {
          Choice(L("已在运行时"), $editor.draft.behavior, Behavior.allCases, width: nil) { $0.title }
        }
        if editor.draft.needsCustom {
          Text(L("新建窗口的 AppleScript")).font(.callout)
          code($editor.draft.customWindow, apple: true, height: 132)
        } else if editor.draft.behavior == .newWindow {
          Text(L("每次按下快捷键都会打开新的应用窗口。")).font(.callout).foregroundStyle(Color.quiet).padding(
            .leading, 114)
        }
      }
    case .shell, .appleScript: scriptOptions
    }
  }
  @ViewBuilder var scriptOptions: some View {
    let apple = editor.draft.kind == .appleScript
    HStack {
      Picker(L("脚本来源"), selection: $editor.draft.fromFile) {
        Text(L("直接输入")).tag(false)
        Text(L("选择脚本文件")).tag(true)
      }.labelsHidden().pickerStyle(.segmented).frame(width: 240)
      Spacer()
      if finder {
        Text(apple ? L("用 on run argv 接收路径") : L("用 \"$@\" 读取全部路径，\"$1\" 读取首项")).foregroundStyle(
          Color.quiet
        ).font(.callout)
      } else {
        Text(editor.draft.kind.title).foregroundStyle(Color.quiet).font(.callout)
      }
    }
    if editor.draft.fromFile {
      row(L("脚本文件")) {
        HStack {
          TextField(L("脚本路径"), text: $editor.draft.file)
          Button(L("浏览…")) { chooseFile(false) }
        }
      }
    } else {
      code($editor.draft.script, apple: apple, height: apple ? 130 : finder ? 78 : 100)
    }
    if !apple {
      row(L("运行方式")) {
        Picker(L("运行方式"), selection: $editor.draft.terminal) {
          Text(L("后台执行")).tag(false)
          Text(L("新终端窗口")).tag(true)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 240)
      }
      row(L("解释器")) {
        HStack(spacing: 24) {
          Choice(L("解释器"), $editor.draft.shell, ["/bin/zsh", "/bin/bash", "/bin/sh"], width: 182) {
            $0
          }
          Toggle(
            editor.draft.shell == "/bin/zsh" ? L("加载 ~/.zshrc") : L("加载登录配置"), isOn: $editor.draft.startup
          ).controlSize(.regular).toggleStyle(.checkbox)
        }
      }
      if !finder || !item.follow {
        row(L("工作目录")) {
          HStack {
            TextField("~", text: $editor.draft.directory)
            Button(L("浏览…")) { chooseFile(true) }
          }
        }
      }
    }
  }
  func code(_ text: Binding<String>, apple: Bool, height: CGFloat) -> some View {
    ScriptEditor(text: text, syntax: apple ? .appleScript : .shell).id(
      "\(editor.draft.id)-\(editor.draft.kind.rawValue)"
    )
    .frame(height: height).background(Color.canvas).clipShape(RoundedRectangle(cornerRadius: 10))
    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.strokeLine))
  }
  func chooseApp() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.applicationBundle]
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier
    else { return }
    if editor.draft.name.isEmpty {
      editor.draft.name = L("打开\(FileManager.default.displayName(atPath: url.path))")
    }
    if id != editor.draft.appID { editor.draft.customWindow = "" }
    editor.draft.appID = id
    editor.draft.appPath = url.path
  }
  func chooseFile(_ directory: Bool) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = directory
    panel.canChooseFiles = !directory
    if !directory {
      panel.allowedContentTypes =
        (editor.draft.kind == .appleScript ? ["scpt", "applescript"] : ["sh", "zsh", "bash"])
        .compactMap { UTType(filenameExtension: $0) }
    }
    guard panel.runModal() == .OK, let path = panel.url?.path else { return }
    if directory { editor.draft.directory = path } else { editor.draft.file = path }
  }
  func record() {
    warning = ""
    store.recording = true
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      guard store.recording else { return event }
      if event.keyCode == 53 {
        warning = ""
        stopRecording()
        return nil
      }
      let combo = Combo(event: event)
      if combo.valid {
        warning = ""
        editor.draft.combo = combo
        stopRecording()
      } else {
        warning = L("请同时按住 ⌘、⌥ 或 ⌃。")
      }
      return nil
    }
  }
  func stopRecording() {
    if let monitor {
      NSEvent.removeMonitor(monitor)
      self.monitor = nil
    }
    if store.recording { store.recording = false }
  }
}
