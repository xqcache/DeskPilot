import SwiftUI

struct MouseScopePicker: View {
  @ObservedObject var model: Model
  @ObservedObject var devices: MouseDevices
  @Binding var scope: MouseScope
  var appPicker = true
  var body: some View {
    let names = model.mouseConfig.remembered.merging(
      Dictionary(uniqueKeysWithValues: devices.connected.map { ($0.id, $0.name) })
    ) { _, v in v }
    HStack(spacing: 9) {
      Choice(L("鼠标型号"), $scope.model, [""] + names.keys.sorted(), width: 166) {
        $0.isEmpty ? L("所有鼠标") : names[$0] ?? $0
      }
      if appPicker {
        Menu {
          Button(L("所有应用")) { scope.app = "" }
          ForEach(model.mouseConfig.apps(scope.model), id: \.self) { id in
            Button(TargetApp(id).name) { scope.app = id }
          }
          Divider()
          Menu(L("运行中的应用程序")) {
            ForEach(model.appsIncludingSelf(), id: \.pid) { a in Button(a.name) { scope.app = a.id } }
          }
          Button(L("从访达中选择…")) { model.choose { scope.app = $0.id } }
        } label: {
          HStack(spacing: 7) {
            if scope.app.isEmpty {
              Image(systemName: "globe").foregroundStyle(Color.action)
            } else {
              AppGlyph(id: scope.app, size: 21)
            }
            Text(scope.app.isEmpty ? L("所有应用") : TargetApp(scope.app).name).lineLimit(1)
            Spacer()
            Image(systemName: "chevron.up.chevron.down").font(.caption)
          }.padding(.horizontal, 10).frame(width: 183, height: 31).background(
            Color.soft, in: RoundedRectangle(cornerRadius: 8))
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
      }
    }
  }
}
struct MouseQuick: View {
  @ObservedObject var model: Model
  @ObservedObject var devices: MouseDevices
  let back: () -> Void
  @State private var scope = MouseScope()
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Box(inset: 14) {
        HStack {
          Button(action: back) { Image(systemName: "chevron.left").frame(width: 24, height: 36) }
          PageIcon(page: .mouse, size: 27)
          Text(L("鼠标增强")).font(.headline)
          Spacer()
          Toggle(L("鼠标增强"), isOn: $model.prefs.mouse)
        }.frame(height: 57)
      }
      Box(inset: 10) {
        MouseScopePicker(model: model, devices: devices, scope: $scope).scaleEffect(0.93).frame(
          width: 337, height: 53)
        Hairline()
        Button(L("跟随指针所在应用"), systemImage: "scope") { usePointer() }.foregroundStyle(.primary)
          .frame(height: 38)
      }
      Text(L("当前配置")).font(.callout).foregroundStyle(Color.quiet)
      Box {
        item(L("平滑滚动"), "water.waves", .purple, \.smooth)
        Hairline()
        item(L("反向滚动"), "arrow.up.arrow.down", .teal, \.reverse)
        Hairline()
        item(L("按键映射"), "cursorarrow.click.2", .blue, \.mapping)
        Hairline()
        item(L("鼠标手势"), "hand.draw", .orange, \.gestures)
      }
      Box {
        Setting(L("滚动来缩放")) {
          Text(L("全局")).foregroundStyle(Color.quiet)
          Toggle(L("滚动来缩放"), isOn: $model.prefs.zoom)
        }
      }
      HStack {
        Button(L("恢复继承")) {
          model.mouseEdit(scope) { v in
            v.smooth = nil
            v.reverse = nil
            v.mapping = nil
            v.gestures = nil
          }
        }
        Spacer()
        Button(L("鼠标增强设置 ›")) { model.show(.mouse) }.foregroundStyle(.primary)
      }.padding(6)
    }.buttonStyle(.plain).toggleStyle(PilotSwitch(small: true)).onAppear { usePointer() }
  }
  func usePointer() {
    devices.resolvePointer()
    let id = devices.latestApp
    scope = MouseScope(model: devices.latestModel, app: id.isEmpty ? (model.target?.id ?? "") : id)
  }
  func item(
    _ name: String, _ symbol: String, _ color: Color, _ path: WritableKeyPath<MouseProfile, Bool?>
  ) -> some View {
    HStack {
      Badge(symbol: symbol, color: color, size: 24)
      Text(name)
      Spacer()
      Toggle(name, isOn: model.mouseValue(scope, path))
    }.frame(height: 49)
  }
}

struct MouseHardware: View {
  @ObservedObject var model: Model
  @ObservedObject var devices: MouseDevices
  var device: MouseDevice
  @Environment(\.dismiss) var dismiss
  @State private var draft: LogiSettings?
  @State private var vendor = false
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Label(L("硬件设置 · ") + device.name, systemImage: "slider.horizontal.3").font(.title2.bold())
      if let value = draft {
        Box {
          if let dpi = value.dpi {
            Meter(
              name: L("指针速度"),
              value: Binding(
                get: { Double(dpi) }, set: { draft?.dpi = Int(($0 / 50).rounded()) * 50 }),
              range: 200...8000, display: "\(dpi) DPI")
            Hairline()
          }
          if let wheel = value.wheel, let threshold = value.threshold {
            Setting(L("主滚轮模式")) {
              Choice(
                L("主滚轮模式"),
                Binding(
                  get: { wheel == 1 ? 1 : threshold == 255 ? 2 : 0 },
                  set: { m in
                    draft?.wheel = m == 1 ? 1 : 2
                    draft?.threshold = m == 2 ? 255 : threshold == 255 ? 30 : threshold
                  }), [0, 1, 2], width: 185
              ) { [L("SmartShift 自动切换"), L("自由滚动"), L("固定段落")][$0] }
            }
            if wheel == 2 && threshold < 255 {
              Meter(
                name: L("切换阈值"),
                value: Binding(get: { Double(threshold) }, set: { draft?.threshold = Int($0) }),
                range: 1...254, display: "\(threshold)")
            }
            Hairline()
          }
          if let r = value.resolution {
            Setting(L("高分辨率滚动")) {
              Toggle(
                L("高分辨率滚动"),
                isOn: Binding(get: { r & 2 != 0 }, set: { draft?.resolution = $0 ? r | 2 : r & ~2 })
              )
            }
          }
          if let inv = value.thumbInvert {
            Setting(L("反转拇指滚轮")) {
              Toggle(L("反转拇指滚轮"), isOn: Binding(get: { inv }, set: { draft?.thumbInvert = $0 }))
            }
          }
          if !value.divertible.isEmpty {
            Setting(L("允许临时接管额外按键")) { Toggle(L("接管"), isOn: $vendor) }
            Text(
              value.divertible.sorted().map(MouseKey.name).joined(separator: "、")
                + L(" · 仅在需要映射或测试时接管。")
            ).font(.caption).padding(.bottom, 12)
          }
        }
      }
      Text(devices.hardware[device.id]?.message ?? L("设备未提供可用的 HID++ 通道。")).foregroundStyle(
        Color.quiet)
      Text(L("硬件参数写入当前设备，不随应用切换。")).font(.callout)
      HStack {
        Button(L("重新读取")) { devices.rescan() }
        Spacer()
        Button(L("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L("应用")) {
          if let draft {
            devices.apply(device.id, draft)
            if vendor {
              model.mouseConfig.vendor.insert(device.id)
            } else {
              model.mouseConfig.vendor.remove(device.id)
            }
          }
        }.buttonStyle(Pill(primary: true)).disabled(draft?.available != true)
      }.buttonStyle(Pill())
    }.padding(24).frame(width: 535).background(Color.canvas).toggleStyle(PilotSwitch())
      .onAppear {
        draft = devices.hardware[device.id]
        vendor = model.mouseConfig.vendor.contains(device.id)
      }
      .onReceive(devices.$hardware) { v in draft = v[device.id] }
  }
}
