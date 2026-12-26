import SwiftUI

struct MouseEditor: View {
  @ObservedObject var model: Model
  let edit: MouseEdit
  @Environment(\.dismiss) var dismiss
  @State var draft = MouseProfile()
  @State var index = 0
  @State var mods: UInt32 = 0
  @State var rule: Rule?
  @State var recording = false
  var key: Int { edit.key }
  var slot: String { edit.direction.map { "g\($0)" } ?? MouseKey.slot(key, index, mods) }
  var profile: MouseProfile {
    var config = model.mouseConfig
    config.profiles[edit.scope.id] = draft
    return config.resolved(edit.scope)
  }
  var choice: MouseAction {
    if edit.direction != nil { return profile.actions[slot] ?? .run(.none) }
    let plan = profile.plan(key, mods: mods)
    return [plan.single, plan.double, plan.hold][index]
  }
  var label: String {
    switch choice {
    case .back, .forward: return "导航"
    case .disabled, .native: return choice.title
    case .run(.rule(let r)): return r.kind.title
    case .run(.key): return "模拟按键"
    case .run(.system): return "系统控制"
    default: return "选择动作"
    }
  }
  func set(_ a: MouseAction?) {
    draft.actions[slot] = a
    if edit.direction == nil && (index == 2 || index == 0 && a?.repeatable != true) {
      draft.repeats[MouseKey.slot(key, 0, mods)] = false
    }
  }
  var menu: some View {
    Menu {
      Button("继承上级") { set(nil) }
      if index == 0 && edit.direction == nil { Button("系统默认") { set(.native) } }
      Button(index == 0 ? "禁用" : "未设置") { set(index == 0 ? .disabled : .run(.none)) }
      Divider()
      Button("智能后退") { set(.back) }
      Button("智能前进") { set(.forward) }
      Button("录制按键…") { recording = true }
      Menu("系统控制") {
        ForEach(SystemAction.allCases, id: \.self) { s in
          Button(s.rawValue) { set(.run(.system(s))) }
        }
      }
      ForEach(Kind.allCases, id: \.self) { kind in
        Button(kind.title) {
          if case .run(.rule(let r)) = choice, r.kind == kind {
            rule = r
          } else {
            rule = Rule(name: MouseKey.name(key) + " · " + kind.title, kind: kind)
          }
        }
      }
    } label: {
      Text(label).frame(width: 149)
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      HStack(spacing: 14) {
        Badge(symbol: edit.direction == nil ? "computermouse" : "hand.draw", color: .blue, size: 41)
        Caption(
          title: edit.direction.map { "手势 · " + MouseKey.directions[$0] } ?? "编辑"
            + MouseKey.name(key),
          note: (edit.scope.model.isEmpty
            ? "所有鼠标"
            : model.wheel.devices.connected.first { $0.id == edit.scope.model }?.name
              ?? edit.scope.model) + "  ·  "
            + (edit.scope.app.isEmpty ? "所有应用" : TargetApp(edit.scope.app).name))
      }
      if edit.direction == nil && key < 1010 {
        Picker("按法", selection: $index) {
          Text("单击").tag(0)
          Text("双击").tag(1)
          Text("长按").tag(2)
        }.pickerStyle(.segmented).labelsHidden()
      }
      Box {
        if edit.direction == nil {
          Setting("修饰键") {
            Choice(
              "修饰键", $mods,
              [
                0, Combo.cmd, Combo.ctrl, Combo.shift, Combo.opt, Combo.cmd | Combo.shift,
                Combo.ctrl | Combo.opt,
              ], width: 176
            ) { m in m == 0 ? "无" : String(Combo(0, m).label.dropLast()) }
          }
          Hairline()
        }
        Setting("动作类型") { menu }
        Hairline()
        Setting("执行动作") {
          if case .run(.rule(let r)) = choice {
            Button(r.name + "  ›") { rule = r }.buttonStyle(InlineAction())
          } else if case .run(.key(let c)) = choice {
            Button {
              recording = true
            } label: {
              KeyCaps(combo: c)
            }.buttonStyle(.plain)
          } else {
            Text(choice.title).foregroundStyle(Color.textInk)
          }
        }
      }
      if choice == .back || choice == .forward {
        Label("VS Code 使用 ⌃− / ⌃⇧−，其他应用使用 ⌘[ / ⌘]。", systemImage: "info.circle").font(.callout)
      }
      if key < 2 { Text("保存后请在 15 秒内确认。超时自动恢复。").foregroundStyle(.orange) }
      if edit.direction == nil && key >= 2 && key < 1010 && index == 0 {
        let plan = profile.plan(key, mods: mods)
        Box {
          Setting("按住时持续连发") {
            Toggle(
              "连发",
              isOn: Binding(
                get: { plan.repeating }, set: { draft.repeats[MouseKey.slot(key, 0, mods)] = $0 })
            ).toggleStyle(PilotSwitch()).disabled(
              !plan.single.repeatable || plan.hold != .run(.none))
          }
        }
      }
      Hairline()
      HStack {
        Button("恢复继承") { set(nil) }.buttonStyle(InlineAction())
        Spacer()
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("保存") {
          if key < 2 {
            model.stageMouse(edit.scope, draft)
          } else {
            model.mouseEdit(edit.scope) { $0 = draft }
          }
          dismiss()
        }.buttonStyle(Pill(primary: true)).disabled(!draft.valid)
      }.buttonStyle(Pill())
    }.padding(25).frame(width: 515).background(Color.canvas)
      .onAppear {
        index = edit.index
        draft = model.mouseConfig.profiles[edit.scope.id] ?? MouseProfile()
      }
      .sheet(isPresented: $recording) {
        InputRecorder(recording: $model.recordingInput) { set(.run(.key($0))) }
      }
      .sheet(item: $rule) { r in
        Editor(
          store: model.keys, runner: model.keys.runner, model: model,
          item: MenuEntry(name: r.name, rule: r), finder: false,
          actionSave: { set(.run(.rule($0))) }, actionPage: .mouse)
      }
  }
}
extension Model {
  func stageMouse(_ scope: MouseScope, _ value: MouseProfile) {
    var test = prefs
    test.mouseConfig?.profiles[scope.id] = value
    wheel.apply(test.mouseRuntime)
    let alert = NSAlert()
    alert.messageText = "保留主键更改？"
    alert.informativeText = "15 秒后自动恢复。按 Esc 可立即撤销。"
    alert.addButton(withTitle: "保留")
    alert.addButton(withTitle: "撤销").keyEquivalent = "\u{1b}"
    let timer = Timer(timeInterval: 15, repeats: false) { _ in NSApp.abortModal() }
    RunLoop.main.add(timer, forMode: .modalPanel)
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      let result = alert.runModal()
      timer.invalidate()
      if result == .alertFirstButtonReturn && self.prefs.mouse {
        self.mouseEdit(scope) { $0 = value }
      } else {
        self.wheel.apply(self.prefs.mouseRuntime)
      }
    }
  }
}
