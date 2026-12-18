import SwiftUI

struct Handset: View {
  let selected: RemoteKey?
  let held: Set<RemoteKey>
  let black: Bool
  var pick: (RemoteKey) -> Void
  @State private var hover: RemoteKey?
  private var casing: LinearGradient {
    let shades: [Double] =
      black ? [0.10, 0.32, 0.24, 0.19, 0.22, 0.10] : [0.62, 0.96, 0.91, 0.83, 0.88, 0.64]
    return LinearGradient(
      colors: shades.map { Color(white: $0) }, startPoint: .leading, endPoint: .trailing)
  }
  private func key(
    _ button: RemoteKey, _ x: CGFloat, _ y: CGFloat, _ d: CGFloat = 27, _ glyph: String? = nil
  ) -> some View {
    let color =
      held.contains(button) ? Color.teal : selected == button ? .action : Color(white: 0.18)
    return Button {
      pick(button)
    } label: {
      Image(systemName: glyph ?? button.symbol).font(
        .system(size: d > 40 ? 14 : 13, weight: .medium)
      )
      .foregroundStyle(button == .power && selected != button ? Color.red : .white)
      .frame(width: d, height: d).background(color.gradient, in: Circle())
      .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 0.8))
      .shadow(color: .black.opacity(0.45), radius: 1, y: 1)
      .scaleEffect(held.contains(button) ? 0.88 : hover == button ? 1.11 : 1)
    }.buttonStyle(.plain).help(button.rawValue).accessibilityLabel(button.rawValue)
      .onHover { hover = $0 ? button : nil }.position(x: x, y: y)
  }
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 31).fill(casing).overlay(
        RoundedRectangle(cornerRadius: 31).stroke(.white.opacity(0.4), lineWidth: 1)
      ).shadow(color: .black.opacity(0.22), radius: 8, y: 7)
      Circle().fill(.black.opacity(0.72)).frame(width: 3).position(x: 56, y: 12)
      key(.power, 26, 34)
      key(.voice, 86, 34)
      Circle().fill(Color(white: 0.15).gradient).frame(width: 94).shadow(radius: 1, y: 1).position(
        x: 56, y: 109)
      key(.up, 56, 74, 24, "chevron.up")
      key(.down, 56, 144, 24, "chevron.down")
      key(.left, 21, 109, 24, "chevron.left")
      key(.right, 91, 109, 24, "chevron.right")
      key(.ok, 56, 109, 45, "checkmark")
      key(.back, 24, 181, 25)
      key(.home, 56, 181, 25)
      key(.menu, 88, 181, 25)
      Capsule().fill(Color(white: 0.14)).frame(width: 31, height: 77).position(x: 56, y: 250)
      key(.louder, 56, 229, 27, "plus")
      key(.quieter, 56, 271, 27, "minus")
      key(.tv, 56, 310, 28)
      Text("xiaomi").font(.system(size: 13, weight: .medium)).foregroundStyle(.gray).position(
        x: 56, y: 354)
    }.frame(width: 112, height: 386).animation(.easeOut(duration: 0.13), value: held).animation(
      .easeOut(duration: 0.13), value: hover)
  }
}
struct RemoteMapping: View {
  @ObservedObject var model: Model
  @ObservedObject var remote: RemoteControl
  @State var selected: RemoteKey = .up
  @State var list = false
  @State var profiles = false
  @State var app = ""
  @State var editing: RemoteKey?
  @State var gesture = 0
  @State var reset = false
  @State private var operation: ProfileOperation?
  @State private var deleting = false
  private var p: RemotePreferences { model.remotePrefs }
  func plan(_ key: RemoteKey) -> KeyPlan { p.mapping(key, app: app) }
  private func edit(_ key: RemoteKey, _ n: Int = 0) {
    gesture = n
    editing = key
  }
  private func add(_ target: TargetApp) {
    if p.bindings.apps[target.id] == nil { model.remotePrefs.bindings.apps[target.id] = [:] }
    app = target.id
    profiles = false
  }
  var body: some View {
    VStack(spacing: 15) {
      HStack {
        profileMenu
        Button {
          operation = .create
        } label: {
          Image(systemName: "plus").frame(width: 18, height: 18)
        }.help("新建配置").accessibilityLabel("新建配置")
        scopeMenu
        Spacer()
        Menu {
          Button(app.isEmpty ? "恢复通用按键" : "恢复此应用的按键") {
            if app.isEmpty {
              model.remotePrefs.bindings.global = [:]
            } else {
              model.remotePrefs.bindings.apps[app] = [:]
            }
          }
          Button("重置这套配置…", role: .destructive) { reset = true }
        } label: {
          Image(systemName: "ellipsis")
        }.fixedSize()
        Picker("显示方式", selection: $list) {
          Text("遥控器").tag(false)
          Text("列表").tag(true)
        }.pickerStyle(.segmented).labelsHidden().frame(width: 165).onChange(of: list) { _, _ in
          profiles = false
        }
      }
      if profiles {
        HStack {
          Text("应用配置").font(.sectionTitle)
          Spacer()
          Button("返回按键映射") { profiles = false }.buttonStyle(.link)
        }
        appPane
      } else if list {
        keyList
      } else {
        diagram
      }
    }.onChange(of: remote.last) { _, k in if let k, editing == nil { selected = k } }
      .onDisappear { remote.testKeys = false }
      .sheet(item: $editing) { key in
        PlanEditor(model: model, button: key, app: app, plan: plan(key), gesture: gesture)
      }
      .sheet(item: $operation) { action in RemoteProfileEditor(model: model, operation: action) }
      .alert("删除「\(p.profileName)」？", isPresented: $deleting) {
        Button("取消", role: .cancel) {}
        Button("删除", role: .destructive) { model.remotePrefs.deleteProfile() }
      } message: {
        Text("这套配置的按键和应用设置将被删除，并切回「全局默认」。")
      }
      .alert("重置「\(p.profileName)」？", isPresented: $reset) {
        Button("取消", role: .cancel) {}
        Button("重置", role: .destructive) {
          model.remotePrefs.bindings = RemoteBindings()
          app = ""
          remote.fixedApp = ""
        }
      } message: {
        Text("清除这套配置的所有自定义按键和应用设置，其他配置不受影响。")
      }
      .onChange(of: p.selectedProfileID) { _, _ in
        app = ""
        profiles = false
        editing = nil
        operation = nil
        reset = false
        deleting = false
        remote.testKeys = false
      }
      .onChange(of: p.bindings.apps.keys.sorted()) { _, ids in
        if !app.isEmpty && !ids.contains(app) { app = "" }
      }
  }

  private var profileMenu: some View {
    Menu {
      RemoteProfileChoices(model: model)
      Divider()
      Button("新建配置…", systemImage: "plus") { operation = .create }
      Button("复制当前配置…", systemImage: "doc.on.doc") { operation = .copy }
      if p.selectedProfileID != nil {
        Button("重命名…", systemImage: "pencil") { operation = .rename }
        Divider()
        Button("删除配置…", systemImage: "trash", role: .destructive) { deleting = true }
      }
    } label: {
      HStack(spacing: 8) {
        Image(systemName: "rectangle.stack").foregroundStyle(Color.action)
        Text(p.profileName).lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 3)
        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold))
      }.padding(.horizontal, 11).frame(width: 182, height: 31)
        .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.textInk)
        .background(Color.soft, in: RoundedRectangle(cornerRadius: 8))
    }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
      .accessibilityLabel("按键配置").accessibilityValue(p.profileName).help(p.profileName)
  }

  private var scopeMenu: some View {
    Menu {
      Button {
        app = ""
        profiles = false
      } label: {
        Label("所有应用", systemImage: app.isEmpty ? "checkmark" : "globe")
      }
      ForEach(p.bindings.apps.keys.sorted(), id: \.self) { id in
        Button {
          app = id
          profiles = false
        } label: {
          Label(TargetApp(id).name, systemImage: app == id ? "checkmark" : "app")
        }
      }
      Divider()
      Menu("添加应用") { addAppItems }
      Button(profiles ? "返回按键映射" : "管理应用配置…", systemImage: "slider.horizontal.3") {
        profiles.toggle()
      }
    } label: {
      Label(app.isEmpty ? "所有应用" : TargetApp(app).name, systemImage: app.isEmpty ? "globe" : "app")
        .lineLimit(1).truncationMode(.middle)
    }.frame(width: 152).help("选择或管理这套配置的应用例外")
  }

  @ViewBuilder private var addAppItems: some View {
    Menu("运行中的应用程序") {
      ForEach(model.apps, id: \.pid) { a in Button(a.name) { add(a) } }
    }
    Button("从访达选择…") { model.choose { add($0) } }
  }

  private var appPane: some View {
    HStack(alignment: .top, spacing: 16) {
      Box(inset: 13) {
        HStack {
          Text("应用配置").font(.sectionTitle)
          Spacer()
          Menu {
            addAppItems
          } label: {
            Image(systemName: "plus.circle")
          }.fixedSize()
        }.frame(height: 56)
        Hairline()
        ForEach([""] + p.bindings.apps.keys.sorted(), id: \.self) { id in
          Button {
            app = id
          } label: {
            HStack {
              if id.isEmpty {
                Image(systemName: "globe").frame(width: 31)
              } else {
                AppGlyph(id: id, size: 31)
              }
              Text(id.isEmpty ? "所有应用" : TargetApp(id).name).lineLimit(1)
              Spacer()
              if id == app { Image(systemName: "checkmark").foregroundStyle(Color.action) }
            }.padding(7).background(
              id == app ? Color.action.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 9)
            )
          }.buttonStyle(.plain).padding(.vertical, 3)
        }
        if !app.isEmpty {
          Button("移除此配置", role: .destructive) {
            model.remotePrefs.bindings.apps[app] = nil
            if remote.fixedApp == app { remote.fixedApp = "" }
            app = ""
          }.padding(.vertical, 12)
        }
      }.frame(width: 230)
      Box {
        Text("未修改的按键沿用全局配置").font(.callout).foregroundStyle(Color.quiet).padding(.vertical, 17)
        ForEach(RemoteKey.allCases) { k in
          Hairline()
          Button {
            edit(k)
          } label: {
            HStack {
              Image(systemName: k.symbol).frame(width: 25).foregroundStyle(Color.indigo)
              Text(k.rawValue)
              Spacer()
              Text(
                !app.isEmpty && p.bindings.apps[app]?[k.rawValue] == nil
                  ? "继承全局"
                  : plan(k).disabled
                    ? "已禁用" : plan(k).tap == .none ? plan(k).hold.title : plan(k).tap.title
              ).foregroundStyle(Color.quiet).lineLimit(1)
              Image(systemName: "chevron.right").font(.caption)
            }.frame(height: 47).contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
      }
    }
  }
  private var keyList: some View {
    Box {
      Grid(horizontalSpacing: 7, verticalSpacing: 0) {
        GridRow {
          ForEach(["按键", "单击", "双击", "长按", "连发"], id: \.self) { s in
            Text(s).frame(maxWidth: .infinity).foregroundStyle(Color.quiet)
          }
        }.frame(height: 46)
        ForEach(RemoteKey.allCases) { key in
          Hairline().gridCellColumns(5)
          GridRow {
            Button {
              edit(key)
            } label: {
              Label(key.rawValue, systemImage: key.symbol)
            }.buttonStyle(.plain)
            ForEach(0..<3, id: \.self) { i in
              let a = [plan(key).tap, plan(key).twice, plan(key).hold][i]
              Button(a == .none ? "—" : a.title) { edit(key, i) }.buttonStyle(.plain).lineLimit(1)
                .foregroundStyle(a == .none ? Color.quiet : .textInk)
            }
            Toggle("连发", isOn: repeatBinding(key)).toggleStyle(PilotSwitch(small: true)).disabled(
              !plan(key).tap.repeatable)
          }.frame(height: 48)
        }
      }
    }
  }
  private func repeatBinding(_ key: RemoteKey) -> Binding<Bool> {
    Binding(
      get: { plan(key).repeatTap },
      set: { v in
        var next = plan(key)
        next.repeatTap = v
        if v { next.hold = .none }
        model.remotePrefs.change(key, app: app, plan: next)
      })
  }
  private var diagram: some View {
    let current = plan(selected)
    return HStack(alignment: .top, spacing: 17) {
      VStack(spacing: 18) {
        Handset(selected: selected, held: remote.held, black: remote.active?.display == "小米蓝牙遥控器 2")
        { selected = $0 }
        Text(remote.active?.display ?? "小米蓝牙遥控器 2 / 2 Pro").font(.callout).foregroundStyle(
          Color.quiet)
      }.frame(width: 265, height: 459).background {
        RoundedRectangle(cornerRadius: 16).fill(Color.action.opacity(0.065))
        Canvas { ctx, size in
          for x in stride(from: 10, to: size.width, by: 15) {
            for y in stride(from: 10, to: size.height, by: 15) {
              ctx.fill(
                Path(ellipseIn: CGRect(x: x, y: y, width: 1.4, height: 1.4)),
                with: .color(.blue.opacity(0.19)))
            }
          }
        }
      }
      VStack(spacing: 16) {
        Box {
          HStack {
            Badge(symbol: selected.symbol, color: .blue, size: 35)
            Text(selected.rawValue).font(.title3.bold())
            Spacer()
            Button(app.isEmpty ? "恢复默认" : "继承全局") {
              model.remotePrefs.change(selected, app: app, plan: nil)
            }.buttonStyle(.link)
          }.frame(height: 81)
          ForEach(0..<3, id: \.self) { i in
            Hairline()
            let a = [current.tap, current.twice, current.hold][i]
            Button {
              edit(selected, i)
            } label: {
              HStack {
                Text(["单击", "双击", "长按"][i])
                Spacer()
                if case .key(let c) = a {
                  KeyCaps(combo: c)
                } else {
                  Text(i == 2 && current.repeatTap ? "跟随连发" : a.title).foregroundStyle(Color.quiet)
                    .lineLimit(1)
                }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.quiet)
              }.frame(height: 58).contentShape(Rectangle())
            }.buttonStyle(.plain)
          }
          Hairline()
          Setting("持续连发", 60) {
            if current.repeatTap {
              Text("每 \(p.intervalMS) 毫秒").font(.callout).foregroundStyle(Color.quiet)
            }
            Toggle("连发", isOn: repeatBinding(selected)).disabled(!current.tap.repeatable)
          }
        }
        Box {
          Setting("按键测试", 50) { Toggle("按键测试", isOn: $remote.testKeys) }
          Text("测试时只显示按键反馈，不执行映射动作。").font(.callout).foregroundStyle(Color.quiet)
          Text(remote.last.map { "刚刚按下   " + $0.rawValue } ?? remote.keyStatus).font(.callout)
            .foregroundStyle(Color.action).padding(.vertical, 13)
        }
      }
    }
  }
}
struct RemoteRecorder: View {
  let store: Store
  let save: (Combo) -> Void
  @Environment(\.dismiss) var dismiss
  @State private var listener: Any?
  var body: some View {
    VStack(spacing: 17) {
      Image(systemName: "keyboard").font(.largeTitle)
      Text("请按下单键或组合键").font(.title3)
      HStack {
        Button("使用 Esc 键") {
          save(Combo(53, 0))
          dismiss()
        }
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
      }
    }.padding(44).onAppear {
      store.recording = true
      listener = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
        let combo = Combo(event: event)
        if combo.code != 53 || combo.modifiers != 0 { save(combo) }
        dismiss()
        return nil
      }
    }.onDisappear {
      if let listener { NSEvent.removeMonitor(listener) }
      store.recording = false
    }
  }
}
struct PlanEditor: View {
  @ObservedObject var model: Model
  let button: RemoteKey, app: String
  @State var plan: KeyPlan
  @State var gesture: Int
  @State private var recording = false
  @State private var rule: Rule?
  @Environment(\.dismiss) var dismiss
  var choice: RemoteAction { [plan.tap, plan.twice, plan.hold][gesture] }
  func assign(_ a: RemoteAction) {
    if gesture == 0 {
      plan.tap = a
      if !a.repeatable { plan.repeatTap = false }
    }
    if gesture == 1 { plan.twice = a }
    if gesture == 2 {
      plan.hold = a
      plan.repeatTap = false
    }
    if a == .dictate {
      plan = KeyPlan(hold: .dictate)
    } else if gesture != 2 && a != .none && plan.hold == .dictate {
      plan.hold = .none
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Label("编辑按键动作 · " + button.rawValue, systemImage: button.symbol).font(.title3.bold())
      Text(model.remotePrefs.profileName + " · " + (app.isEmpty ? "所有应用" : TargetApp(app).name))
        .lineLimit(1).foregroundStyle(Color.quiet)
      Picker("手势", selection: $gesture) {
        Text("单击").tag(0)
        Text("双击").tag(1)
        Text("长按").tag(2)
      }.pickerStyle(.segmented).labelsHidden()
      LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
        Button("模拟按键", systemImage: "keyboard") { recording = true }
        Menu("系统控制", systemImage: "speaker.wave.2") {
          ForEach(RemoteSystem.allCases, id: \.self) { s in
            Button(s.rawValue) { assign(.system(s)) }
          }
        }
        ForEach(Kind.allCases, id: \.self) { kind in
          Button(kind.title, systemImage: kind.icon) {
            if case .rule(let existing) = choice, existing.kind == kind {
              rule = existing
            } else {
              rule = Rule(name: button.rawValue + " · " + kind.title, kind: kind)
            }
          }
        }
      }.buttonStyle(.bordered).controlSize(.large)
      if button == .voice && gesture == 2 {
        Button("按住说话", systemImage: "mic.fill") { assign(.dictate) }
      }
      HStack {
        Text("当前动作")
        Spacer()
        Text(choice.title).lineLimit(1)
        Button("清除") { assign(.none) }
      }
      .padding().background(Color.soft, in: RoundedRectangle(cornerRadius: 12))
      if plan.tap.repeatable {
        Toggle(
          "按住时持续连发单击动作",
          isOn: Binding(
            get: { plan.repeatTap },
            set: {
              plan.repeatTap = $0
              if $0 { plan.hold = .none }
            }))
        Text("持续连发和长按动作只能选一种。").foregroundStyle(Color.quiet).font(.callout)
      }
      Hairline()
      HStack {
        Button(app.isEmpty ? "恢复默认" : "继承全局") {
          model.remotePrefs.change(button, app: app, plan: nil)
          dismiss()
        }
        Button("禁用按键") { plan = KeyPlan() }
        Spacer()
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("保存") {
          model.remotePrefs.change(button, app: app, plan: plan)
          dismiss()
        }.buttonStyle(Pill(primary: true)).disabled(!plan.valid)
      }.buttonStyle(Pill())
    }.padding(26).frame(width: 548).background(Color.paper)
      .sheet(isPresented: $recording) { RemoteRecorder(store: model.keys) { assign(.key($0)) } }
      .sheet(item: $rule) { r in
        Editor(
          store: model.keys, runner: model.keys.runner, model: model,
          item: MenuEntry(name: r.name, rule: r), finder: false, remoteSave: { assign(.rule($0)) })
      }
  }
}
