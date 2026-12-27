import SwiftUI

struct MouseSettings: View {
  @ObservedObject var model: Model
  @ObservedObject var devices: MouseDevices
  @StateObject private var batteries = BatteryMonitor()
  @State var tab = 0
  @State var scope = MouseScope()
  @State var selected = 3
  @State var layout = 0
  @State var learning = false
  @State var hardware: MouseDevice?
  @State var editor: MouseEdit?
  @State var direction = 6
  @State var trial = false
  @State var search = ""
  @State var modified = false
  @State var zoomDialog = false
  @State var reset = false
  @State var recorder = false
  @State var message = ""
  var config: MouseConfig { model.mouseConfig }
  var current: MouseProfile { config.resolved(scope) }
  var custom: MouseProfile { config.profiles[scope.id] ?? MouseProfile() }
  var device: MouseDevice? { devices.connected.first { $0.id == scope.model } }
  var isMaster: Bool { device?.master ?? (scope.model == "1133:45108") }
  var controls: [Int] {
    let common = devices.connected.flatMap(\.controls)
    var keys = Set(device?.controls ?? (scope.model.isEmpty ? common : [0, 1, 2, 3, 4]))
    if scope.model.isEmpty {
      for actual in config.learned.values { keys.formUnion(actual) }
    } else {
      keys.formUnion(config.learned[scope.model] ?? [])
    }
    if keys.isEmpty { keys = [0, 1, 2, 3, 4, MouseKey.up, MouseKey.down] }
    return keys.sorted()
  }
  func binding<T>(_ key: WritableKeyPath<MouseProfile, T?>) -> Binding<T> {
    model.mouseValue(scope, key)
  }
  func edit(_ fn: (inout MouseProfile) -> Void) { model.mouseEdit(scope, fn) }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      SettingsTabs(
        labels: [L("设备管理"), L("滚动设置"), L("滚动来缩放"), L("按键映射"), L("鼠标手势"), L("应用配置"), L("高级设置"), L("使用统计")], tab: $tab)
      if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.orange) }
      switch tab {
      case 0: if learning { learningView } else { devicesView }
      case 1: scroll
      case 2: zoom
      case 3: mappingView
      case 4: gestureView
      case 5: apps
      case 6: advanced
      default: MouseStats(model: model, devices: devices)
      }
    }.toggleStyle(PilotSwitch()).buttonStyle(.plain)
      .onAppear {
        if !model.smoke { devices.rescan() }
      }
      .onChange(of: tab) { _, new in
        if new != 0 || !learning {
          devices.testing = false
          learning = false
        }
        message = ""
        model.mouseTab = new
      }
      .onChange(of: model.mouseTab) { _, n in tab = n }
      .onChange(of: scope.model) { _, _ in
        if !controls.contains(selected) { selected = controls.first ?? 2 }
        layout =
          isMaster ? (selected == 3 || selected == 4 || selected == MouseKey.thumb ? 1 : 0) : 2
        if !learning { devices.testing = false }
      }
      .onChange(of: devices.testing) { _, active in if !active { learning = false } }
      .onChange(of: devices.last) { _, key in
        if let key, devices.testing, tab == 3 {
          selected = key
          layout =
            key == 3 || key == 4 || key == MouseKey.thumb
            ? 1 : key <= 2 || key == MouseKey.mode ? 0 : 2
        }
      }
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
      ) { _ in devices.testing = false }
      .onDisappear { devices.testing = false }
      .sheet(item: $hardware) { dev in MouseHardware(model: model, devices: devices, device: dev) }
      .sheet(item: $editor) { draft in MouseEditor(model: model, edit: draft) }
      .sheet(isPresented: $zoomDialog) { MouseZoomChoice(model: model, scope: scope) }
      .sheet(isPresented: $recorder) {
        InputRecorder(recording: $model.recordingInput) { c in
          if c.valid && !model.keys.rules.contains(where: { $0.combo == c && $0.enabled }) {
            model.mouseConfig.emergency = c
            message = ""
          } else {
            message = L("请使用带修饰键且未被快捷键占用的组合。")
          }
        }
      }
      .sheet(isPresented: $trial) { GestureTrial(profile: current) }
      .alert(L("还原鼠标增强配置？"), isPresented: $reset) {
        Button(L("取消"), role: .cancel) {}
        Button(L("还原"), role: .destructive) {
          var c = MouseConfig()
          c.record = config.record
          c.remembered = config.remembered
          c.learned = config.learned
          for (id, mode) in Preferences().modes {
            c.profiles["|" + id] = MouseProfile(zoomMode: mode)
          }
          model.mouseConfig = c
          scope = MouseScope()
        }
      } message: {
        Text(L("移除自定义映射和应用规则。保留统计记录和设备检测结果。"))
      }
  }
  var scopes: some View {
    MouseScopePicker(model: model, devices: devices, scope: $scope)
  }
  var devicesView: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text(L("已连接 · \(devices.connected.count)")).font(.sectionTitle)
        Spacer()
        Button(L("重新检测"), systemImage: "arrow.clockwise") {
          devices.rescan()
          batteries.refresh()
        }.buttonStyle(Pill())
      }
      if !CGPreflightListenEventAccess() && !model.smoke {
        HStack {
          Text(L("允许输入监控后可识别鼠标型号和额外按键。")).foregroundStyle(.orange)
          Spacer()
          Button(L("打开设置")) { model.settings("ListenEvent") }.buttonStyle(Pill())
        }
      }
      if !devices.status.isEmpty { Text(devices.status).foregroundStyle(.orange) }
      if devices.connected.isEmpty {
        Box {
          Setting(L("所有鼠标"), 82) {
            Button(L("通用按键映射")) {
              scope = MouseScope()
              layout = 2
              tab = 3
            }.buttonStyle(Pill(primary: true))
          }
        }
      }
      ForEach(devices.connected) { dev in
        Box(inset: 16) {
          HStack(spacing: 23) {
            ZStack {
              RoundedRectangle(cornerRadius: 14).fill(Color.soft)
              MouseArtwork(master: dev.master, side: false).padding(12)
            }.frame(width: 169, height: 168)
            VStack(alignment: .leading, spacing: 12) {
              HStack {
                Text(dev.name).font(.title2.bold()).lineLimit(1)
                if devices.hardware[dev.id]?.available == true {
                  Text(L("增强模式")).font(.caption).foregroundStyle(.green)
                }
                Spacer()
                if dev.isBluetooth {
                  let level = dev.batteryLevel(in: batteries.reports)
                  let label = level.map { "\($0)%" } ?? "—"
                  Label(label, systemImage: "battery.\(min(4, ((level ?? 0) + 12) / 25) * 25)")
                    .font(.headline).monospacedDigit().fixedSize()
                    .foregroundStyle(level.map { $0 <= 20 ? Color.orange : .green } ?? Color.quiet)
                    .accessibilityLabel(L("鼠标电量 \(label)"))
                    .help(
                      level == nil
                        ? (batteries.message.isEmpty ? L("暂未读到电量") : batteries.message)
                        : L("剩余电量 \(label)"))
                }
              }
              Text(dev.transport + "  ·  " + dev.id).font(.callout).foregroundStyle(Color.quiet)
              Hairline()
              Text(
                L("可配置 \(dev.availableControls(config.learned[dev.id]).count) 项（含滚轮方向）   ·   已实测 \(config.learned[dev.id]?.count ?? 0) 项")
              )
              .foregroundStyle(Color.quiet)
              HStack {
                Button(L("按键映射")) {
                  scope = MouseScope(model: dev.id)
                  layout = dev.master ? 0 : 2
                  selected = dev.controls.contains(2) ? 2 : dev.controls.first ?? 0
                  tab = 3
                }.buttonStyle(Pill(primary: true, small: true))
                Button(L("学习与检测")) {
                  scope = MouseScope(model: dev.id)
                  startTest()
                }.buttonStyle(Pill(small: true))
                if devices.hardware[dev.id] != nil {
                  Button(L("硬件设置")) { hardware = dev }.buttonStyle(Pill(small: true))
                }
              }
            }
          }.padding(.vertical, 16)
        }
      }
      let gone = config.remembered.keys.filter { id in !devices.connected.contains { $0.id == id } }
        .sorted()
      if !gone.isEmpty {
        DisclosureGroup(L("未连接的鼠标 · \(gone.count)")) {
          ForEach(gone, id: \.self) { id in
            Setting(config.remembered[id] ?? id) {
              Button(L("编辑配置")) {
                scope = MouseScope(model: id)
                tab = 3
              }.buttonStyle(InlineAction())
            }
          }
        }
      }
      Text(L("同型号共用配置。无法确认来源时，使用「所有鼠标」的规则。")).font(.callout).foregroundStyle(Color.quiet)
    }
    .onChange(of: Set(devices.connected.flatMap(\.batteryIDs)), initial: true) { _, ids in
      if !model.smoke { batteries.selectIDs(ids) }
    }
    .onDisappear { batteries.selectIDs([]) }
  }
  func startTest() {
    guard model.prefs.mouse && model.wheel.active else {
      message = L("请先启用鼠标增强，并检查辅助功能权限。")
      return
    }
    learning = true
    devices.testing = true
  }
  var learningView: some View {
    VStack(alignment: .leading, spacing: 14) {
      Box {
        HStack {
          Badge(symbol: "scope", color: .blue, size: 38)
          Caption(title: L("学习与检测"), note: L("按下实体键进行识别。按 Esc 退出，不执行映射或计入统计。"))
          Spacer()
          Button(L("结束检测")) {
            devices.testing = false
            learning = false
          }.buttonStyle(Pill()).keyboardShortcut(.cancelAction)
        }.frame(minHeight: 76)
      }
      HStack(alignment: .top, spacing: 16) {
        VStack(spacing: 18) {
          Text(device?.name ?? L("所有鼠标")).font(.headline)
          MouseDiagram(
            master: isMaster,
            side: [3, 4, MouseKey.thumb, MouseKey.left, MouseKey.right].contains(
              devices.last ?? -1), selected: devices.last, keys: controls
          ) { _ in }.frame(height: 245)
          Text(devices.last.map { L("刚刚按下  ·  ") + MouseKey.name($0) } ?? L("等待按键…")).foregroundStyle(
            Color.textInk)
        }.frame(maxWidth: .infinity).padding(.vertical, 18).background(
          Color.soft, in: RoundedRectangle(cornerRadius: 16))
        Box {
          Setting(L("检测结果")) { Text(L("本次 \(devices.observed.count) 项")).foregroundStyle(Color.quiet) }
          ForEach(Array(Set(controls).union(devices.observed)).sorted(), id: \.self) { k in
            let seen =
              devices.observed.contains(k) || config.learned[scope.model]?.contains(k) == true
            Hairline()
            Setting(MouseKey.name(k), 39) {
              if k < 32 { Text(L("按键 \(k)")).font(.caption).foregroundStyle(Color.quiet) }
              Text(seen ? L("已识别") : L("待验证")).foregroundStyle(seen ? .green : .orange)
            }
          }
        }
      }
    }
  }
  var scroll: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        scopes
        Spacer()
        Button(scope.global ? L("恢复默认") : L("恢复继承")) { edit { $0.clearScroll() } }.foregroundStyle(
          Color.textInk)
      }
      Box {
        Setting(L("平滑滚动"), 62) {
          Toggle(L("垂直"), isOn: binding(\.vertical)).toggleStyle(.checkbox)
          Toggle(L("水平"), isOn: binding(\.horizontal)).toggleStyle(.checkbox).padding(.trailing, 18)
          Toggle(L("平滑滚动"), isOn: binding(\.smooth))
        }
        Hairline()
        Setting(L("反向滚动"), 59) { Toggle(L("反向滚动"), isOn: binding(\.reverse)) }
      }
      HStack(alignment: .top, spacing: 18) {
        VStack(spacing: 16) {
          Box {
            Meter(
              name: L("每格距离"), value: binding(\.speed), range: 8...180,
              display: L("\(Int(current.speed!)) 像素"))
            Hairline()
            Meter(
              name: L("滚动速度"), value: binding(\.rate), range: 0.5...5,
              display: String(format: "%.1f×", current.rate!))
            Hairline()
            Meter(
              name: L("滚动死区"), value: binding(\.dead), range: 0...10,
              display: L("\(Int(current.dead!)) 像素"))
            Hairline()
            Meter(
              name: L("动画时长"), value: binding(\.duration), range: 40...650,
              display: L("\(Int(current.duration!)) 毫秒"))
          }
          Box {
            modifier(L("加速滚动"), \.accelerate)
            Hairline()
            modifier(L("切换滚动轴"), \.swap)
            Hairline()
            modifier(L("临时禁用"), \.bypass)
          }
        }
        WheelPreview(zoom: false, prefs: model.prefs.preview(scope)).frame(width: 288)
      }
      Button(L("调整滚动来缩放 ›")) { tab = 2 }.foregroundStyle(Color.textInk)
    }
  }
  func modifier(_ name: String, _ path: WritableKeyPath<MouseProfile, MouseBoost?>) -> some View {
    Setting(name) { Choice(name, binding(path), MouseBoost.allCases) { $0.rawValue.uiText } }
  }
  var zoom: some View {
    VStack(alignment: .leading, spacing: 16) {
      Box {
        HStack(spacing: 14) {
          Badge(symbol: "plus.magnifyingglass", color: .teal, size: 40)
          Caption(
            title: L("启用滚动来缩放"),
            note: model.prefs.zoom ? L("适用于所有鼠标和应用，可在下方单独调整。") : L("已保留配置。平滑滚动、按键映射和手势仍可独立使用。"))
          Spacer()
          Toggle(L("启用滚动来缩放"), isOn: $model.prefs.zoom)
        }.frame(minHeight: 75)
      }
      VStack(spacing: 16) {
        HStack {
          scopes
          Spacer()
          Button(scope.global ? L("恢复默认") : L("恢复继承")) { edit { $0.clearZoom() } }.foregroundStyle(
            Color.textInk)
        }
        HStack(alignment: .top, spacing: 16) {
          Box {
            Setting(L("触发键"), 62) {
              Choice(L("触发键"), binding(\.trigger), Trigger.allCases, width: 182) { $0.rawValue.uiText }
            }
            Hairline()
            Setting(L("缩放方式"), 62) {
              Choice(L("缩放方式"), binding(\.zoomMode), ZoomMode.allCases, width: 182) { $0.rawValue.uiText }
            }
            Hairline()
            Meter(
              name: L("灵敏度"), value: binding(\.power), range: 0.25...3,
              display: String(format: "%.2f×", current.power!))
            Hairline()
            Setting(L("反转缩放方向"), 62) { Toggle(L("反转"), isOn: binding(\.invertZoom)) }
            Hairline()
            Setting(L("接管连续滚动设备"), 62) { Toggle(L("接管连续滚动设备"), isOn: binding(\.continuous)) }
            Hairline()
            Setting(L("惯性缩放"), 62) {
              Toggle(L("惯性缩放"), isOn: binding(\.inertia)).disabled(!current.continuous!)
            }
          }
          WheelPreview(zoom: true, prefs: model.prefs.preview(scope)).frame(width: 288)
        }
      }.disabled(!model.prefs.zoom).opacity(model.prefs.zoom ? 1 : 0.53)
      HStack {
        Label(L("缩放跟随指针所在的窗口"), systemImage: "rectangle.on.rectangle").foregroundStyle(Color.quiet)
        Spacer()
        Button(L("管理应用规则 ›")) { tab = 5 }.foregroundStyle(Color.textInk)
      }
    }
  }
}
