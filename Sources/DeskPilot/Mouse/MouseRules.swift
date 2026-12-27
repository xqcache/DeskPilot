import SwiftUI

extension MouseSettings {
  var apps: some View {
    let list =
      [""]
      + config.apps(scope.model).filter {
        search.isEmpty || TargetApp($0).name.localizedCaseInsensitiveContains(search)
          || $0.localizedCaseInsensitiveContains(search)
      }
    return VStack(alignment: .leading, spacing: 15) {
      HStack {
        MouseScopePicker(model: model, devices: devices, scope: $scope, appPicker: false)
        Spacer()
        AppPicker(model: model, title: L("添加应用"), runningApps: model.appsIncludingSelf()) { app in
          scope.app = app.id
          search = ""
          model.mouseEdit(scope) { _ in }
        }
      }
      HStack(alignment: .top, spacing: 16) {
        Box(inset: 11) {
          TextField(L("搜索应用"), text: $search).textFieldStyle(.roundedBorder).padding(.vertical, 12)
          ScrollView {
            VStack(spacing: 5) {
              ForEach(list, id: \.self) { id in
                Button {
                  scope.app = id
                } label: {
                  HStack {
                    if id.isEmpty {
                      Image(systemName: "globe").frame(width: 27)
                    } else {
                      AppGlyph(id: id, size: 27)
                    }
                    Text(id.isEmpty ? L("所有应用") : TargetApp(id).name).lineLimit(1).truncationMode(
                      .middle)
                    Spacer(minLength: 0)
                    if id == scope.app {
                      Image(systemName: "checkmark").foregroundStyle(Color.action)
                    }
                  }.padding(.horizontal, 9).frame(height: 45).background(
                    id == scope.app ? Color.action.opacity(0.12) : .clear,
                    in: RoundedRectangle(cornerRadius: 10)
                  ).contentShape(Rectangle())
                }.buttonStyle(.plain)
              }
            }
          }.frame(height: 333)
          Hairline()
          Button(L("移除此配置"), systemImage: "minus.circle") {
            model.mouseConfig.profiles[scope.id] = nil
            scope.app = ""
          }.frame(height: 50).disabled(scope.app.isEmpty || config.profiles[scope.id] == nil)
        }.frame(width: 237)
        Box {
          HStack {
            if !scope.app.isEmpty { AppGlyph(id: scope.app, size: 40) }
            VStack(alignment: .leading, spacing: 5) {
              Text(scope.app.isEmpty ? L("所有应用") : TargetApp(scope.app).name).font(.headline)
                .lineLimit(1)
              Text(L("未修改的项目沿用上级配置")).font(.caption).foregroundStyle(Color.quiet)
            }
            Spacer()
            Button(L("全部恢复")) { edit { $0 = MouseProfile() } }.foregroundStyle(Color.textInk)
          }.frame(height: 78)
          Hairline()
          Toggle(L("只看已修改"), isOn: $modified).toggleStyle(.checkbox).frame(height: 45)
          appRow(L("平滑滚动"), "water.waves", current.smooth! ? L("开启") : L("关闭"), custom.smooth != nil) {
            tab = 1
          }
          appRow(
            L("滚动来缩放"), "plus.magnifyingglass",
            model.prefs.zoom ? current.zoomMode!.rawValue.uiText : L("全局已关闭"), custom.zoomMode != nil
          ) {
            if scope.app.isEmpty || !model.prefs.zoom { tab = 2 } else { zoomDialog = true }
          }
          ForEach(controls, id: \.self) { key in
            let changed =
              custom.actions.keys.contains { $0.hasPrefix("\(key):") }
              || custom.repeats.keys.contains { $0.hasPrefix("\(key):") }
            appRow(MouseKey.name(key), "computermouse", current.plan(key).single.title, changed) {
              selected = key
              layout = 2
              tab = 3
            }
          }
          appRow(
            L("鼠标手势"), "hand.draw", current.gestures! ? L("开启") : L("关闭"),
            custom.gestures != nil || custom.actions.keys.contains { $0.hasPrefix("g") }
          ) { tab = 4 }
          if modified && custom == MouseProfile() {
            Text(L("暂无单独设置")).padding(.vertical, 28).foregroundStyle(Color.quiet)
          }
        }
      }
    }
  }
  @ViewBuilder func appRow(
    _ name: String, _ icon: String, _ value: String, _ changed: Bool, _ go: @escaping () -> Void
  ) -> some View {
    if !modified || changed {
      Hairline()
      Button(action: go) {
        HStack {
          Image(systemName: icon).frame(width: 24).foregroundStyle(Color.action)
          Text(name)
          Spacer()
          Text(changed ? L("自定义") : L("继承")).font(.caption).foregroundStyle(
            changed ? Color.textInk : Color.quiet)
          Text(value).lineLimit(1)
          Image(systemName: "chevron.right").font(.caption)
        }.frame(height: 53).contentShape(Rectangle())
      }.buttonStyle(.plain)
    }
  }
  var advanced: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(L("指针与安全")).font(.sectionTitle)
      Box {
        Setting(L("滚轮和按键目标")) { Text(L("指针所在的窗口")).foregroundStyle(Color.quiet) }
        Hairline()
        Setting(L("保护左键和右键")) { Toggle(L("主键保护"), isOn: $model.mouseConfig.protect) }
        Hairline()
        Setting(L("紧急暂停快捷键")) {
          Button {
            recorder = true
          } label: {
            KeyCaps(combo: config.emergency)
          }
        }
      }
      Text(L("修改主键后需在 15 秒内确认，超时自动恢复。")).font(.callout).foregroundStyle(Color.quiet)
      Text(L("按键时序")).font(.sectionTitle)
      Box {
        timing(L("双击间隔"), $model.mouseConfig.doubleMS, 100...600)
        Hairline()
        timing(L("长按判定"), $model.mouseConfig.holdMS, 250...1200)
        Hairline()
        timing(L("连发延迟"), $model.mouseConfig.delayMS, 200...1200)
        Hairline()
        timing(L("连发间隔"), $model.mouseConfig.intervalMS, 40...500)
      }
      Text(L("连发与长按互斥。鼠标驱动已接管的按键可能无法识别，可切换为系统默认后重试。")).font(.callout).foregroundStyle(Color.quiet)
      Button(L("还原鼠标增强配置…")) { reset = true }.buttonStyle(Pill())
    }
  }
  func timing(_ name: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
    Setting(name) { Stepper(L("\(value.wrappedValue) 毫秒"), value: value, in: range, step: 10) }
  }
}
struct MouseZoomChoice: View {
  @ObservedObject var model: Model
  let scope: MouseScope
  @Environment(\.dismiss) var dismiss
  @State var choice = 0
  var body: some View {
    VStack(alignment: .leading, spacing: 19) {
      Label(L("滚动来缩放"), systemImage: "plus.magnifyingglass").font(.title2.bold())
      Text(TargetApp(scope.app).name).foregroundStyle(Color.quiet)
      Box {
        Picker(L("此应用"), selection: $choice) {
          Text(L("继承上级配置")).tag(0)
          Text(L("仅在此应用中关闭")).tag(1)
          Text(L("自定义缩放方式…")).tag(2)
        }.labelsHidden().pickerStyle(.radioGroup).padding(.vertical, 22)
      }
      Text(L("关闭时，将触发键和滚轮交给此应用处理。")).foregroundStyle(Color.quiet)
      HStack {
        Spacer()
        Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(choice == 2 ? L("继续") : L("保存")) {
          if choice == 2 {
            model.mouseTab = 2
          } else {
            model.mouseEdit(scope) { if choice == 0 { $0.clearZoom() } else { $0.zoomMode = .off } }
          }
          dismiss()
        }.buttonStyle(Pill(primary: true))
      }.buttonStyle(Pill())
    }.padding(25).frame(width: 470).background(Color.canvas)
      .onAppear {
        let m = model.mouseConfig.profiles[scope.id]?.zoomMode
        choice = m == nil ? 0 : m == .off ? 1 : 2
      }
  }
}
struct MouseStats: View {
  @ObservedObject var model: Model
  @ObservedObject var devices: MouseDevices
  @State var period = UsagePeriod.week
  @State var scope = MouseScope()
  @State var clear = false
  @State var refresh = 0
  var usage: MouseUsage { model.wheel.usage }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Picker(L("时段"), selection: $period) {
          ForEach(UsagePeriod.allCases, id: \.self) { p in Text(p.rawValue.uiText).tag(p) }
        }.labelsHidden().pickerStyle(.segmented).frame(width: 238)
        MouseScopePicker(model: model, devices: devices, scope: $scope, appPicker: false)
        Spacer()
        Text(L("记录使用统计"))
        Toggle(L("记录使用统计"), isOn: $model.mouseConfig.record)
      }
      TimelineView(.periodic(from: .now, by: 3)) { context in
        let totals = usage.totals(period, model: scope.model, at: context.date)
        report(totals)
      }.id(refresh)
      if usage.error { Text(L("统计数据库读写失败。")).foregroundStyle(.orange) }
      HStack {
        Label(L("仅本机保存每日计数和应用标识，不记录输入内容。"), systemImage: "lock")
        Spacer()
        Button(L("清空记录")) { clear = true }.foregroundStyle(Color.textInk)
      }.font(.callout).foregroundStyle(Color.quiet)
    }.onAppear { if !model.smoke { usage.load() } }
      .alert(L("清空所有鼠标使用统计？"), isPresented: $clear) {
        Button(L("取消"), role: .cancel) {}
        Button(L("清空"), role: .destructive) {
          usage.clear()
          refresh += 1
        }
      }
  }
  func report(_ t: MouseTotals) -> some View {
    VStack(spacing: 16) {
      HStack(spacing: 11) {
        ForEach(0..<4, id: \.self) { i in
          Box(inset: 13) {
            VStack(alignment: .leading, spacing: 8) {
              Label {
                Text([L("按键次数"), L("滚动格数"), L("缩放次数"), L("手势次数")][i])
              } icon: {
                Image(systemName: ["cursorarrow.click.2", "water.waves", "plus.magnifyingglass", "hand.draw"][i])
                  .foregroundStyle([Color.action, .purple, .teal, .orange][i])
              }
              Text([t.count, t.scroll, t.zoom, t.gestures][i].formatted()).font(.title.bold())
                .monospacedDigit()
            }.padding(.vertical, 16)
          }
        }
      }
      HStack(alignment: .top, spacing: 15) {
        Box {
          Text(L("按键分布")).font(.sectionTitle).padding(.vertical, 18)
          HStack {
            if scope.model == "1133:45108"
              || scope.model.isEmpty && devices.connected.count == 1
                && devices.connected.first?.master == true
            {
              MouseArtwork(master: true, side: false).frame(width: 128, height: 191).overlay {
                ForEach(0..<5, id: \.self) { i in
                  let w =
                    CGFloat(t.buttons[i, default: 0]) / CGFloat(max(t.buttons.values.max() ?? 1, 1))
                  if w > 0 {
                    Circle().fill(.orange.opacity(0.65)).frame(width: 12 + 22 * w).blur(radius: 3)
                      .position(x: [45, 97, 73, 25, 29][i], y: [44, 44, 45, 82, 64][i])
                  }
                }
              }
            }
            VStack {
              ForEach(t.buttons.keys.sorted { t.buttons[$0]! > t.buttons[$1]! }, id: \.self) { k in
                HStack {
                  Text(MouseKey.name(k))
                  Spacer()
                  Text(t.buttons[k, default: 0].formatted())
                }
                ProgressView(
                  value: Double(t.buttons[k, default: 0]), total: Double(max(1, t.count)))
              }
              if t.count == 0 { Text(L("暂无按键记录")).foregroundStyle(Color.quiet) }
            }
          }.frame(minHeight: 204).padding(.bottom, 14)
        }
        Box {
          Text(L("按应用统计")).font(.sectionTitle).padding(.vertical, 18)
          VStack(spacing: 11) {
            ForEach(t.apps.keys.sorted { t.apps[$0]! > t.apps[$1]! }, id: \.self) { id in
              HStack {
                AppGlyph(id: id, size: 25)
                Text(id.isEmpty ? L("其他应用") : TargetApp(id).name).lineLimit(1)
                Spacer()
                Text(t.apps[id, default: 0].formatted())
              }
            }
            if t.apps.isEmpty { Text(L("暂无应用记录")).foregroundStyle(Color.quiet) }
          }.frame(minHeight: 204).padding(.bottom, 14)
        }.frame(width: 276)
      }
    }
  }
}
