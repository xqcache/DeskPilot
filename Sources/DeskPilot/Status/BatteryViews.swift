import SwiftUI

struct BatteryDetail: View {
  @ObservedObject var monitor: BatteryMonitor
  let device: BatteryDevice
  let open: () -> Void

  var body: some View {
    let report = monitor.reports.first { $0.id == device.id }
    VStack(alignment: .leading, spacing: 14) {
      Label(device.name, systemImage: device.symbol).font(.headline)
      Text(report?.label ?? "—").font(.system(size: 34, weight: .semibold)).monospacedDigit()
      if let level = report?.level {
        ProgressView(value: Double(level), total: 100).tint(level < 15 ? .orange : .green)
      }
      if let detail = report?.detail, !detail.isEmpty {
        Text(detail).foregroundStyle(.secondary)
      } else if report?.level == nil {
        Text(monitor.message.isEmpty ? L("设备未连接或暂未上报电量") : monitor.message)
          .foregroundStyle(.secondary)
      }
      Divider()
      Button(L("菜单栏增强设置"), systemImage: "gearshape", action: open)
        .buttonStyle(.plain).focusable(false)
    }.padding(18).frame(width: 270)
  }
}

struct BatterySettings: View {
  @ObservedObject var model: Model
  @ObservedObject var monitor: BatteryMonitor
  @State private var adding = false
  private var devices: [BatteryDevice] { model.barPrefs.devices }

  private var chooser: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(L("选择蓝牙设备")).font(.headline)
        Spacer()
        if monitor.loading { ProgressView().controlSize(.small) }
        Button(L("刷新"), systemImage: "arrow.clockwise") { monitor.refresh() }
          .buttonStyle(.borderless).disabled(monitor.loading)
      }
      Text(monitor.message.isEmpty ? L("仅可添加已连接并上报电量的设备。") : monitor.message)
        .foregroundStyle(.secondary).font(.callout)
      if monitor.reports.isEmpty {
        Text(monitor.loading ? L("正在读取电量…") : L("暂未发现设备，请检查连接并刷新。"))
          .foregroundStyle(.secondary).frame(height: 40)
      } else {
        ScrollView {
          VStack(spacing: 0) {
            ForEach(monitor.reports) { item in
              let added = devices.contains { $0.id == item.id }
              Button {
                model.barPrefs.addBattery(item)
                adding = false
              } label: {
                HStack {
                  Image(systemName: item.device.symbol).frame(width: 23)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(item.device.name).lineLimit(1)
                    Text(String(item.id.suffix(6))).font(.caption.monospaced()).foregroundStyle(
                      .secondary)
                  }
                  Spacer()
                  Text(added ? L("已添加") : item.level == nil ? L("未读到电量") : item.label)
                    .foregroundStyle(.secondary)
                  if !added && item.level != nil {
                    Image(systemName: "plus.circle.fill").foregroundStyle(.blue)
                  }
                }.frame(height: 48).contentShape(Rectangle())
              }.buttonStyle(.plain).disabled(added || item.level == nil)
            }
          }
        }.frame(height: min(288, CGFloat(monitor.reports.count * 48)))
      }
    }.padding(16).frame(width: 345)
      .onAppear { if !model.smoke { monitor.browse(true) } }
      .onDisappear { if !model.smoke { monitor.browse(false) } }
  }

  var body: some View {
    HStack {
      Text(L("蓝牙设备电量")).font(.sectionTitle)
      Spacer()
      Button(L("添加设备"), systemImage: "plus") { adding = true }
        .buttonStyle(InlineAction()).popover(isPresented: $adding) { chooser }
    }.frame(height: 44)
    Box(inset: 17) {
      if devices.isEmpty {
        Label(L("添加的设备默认只在快捷面板显示，可单独勾选「菜单栏」。"), systemImage: "battery.75")
          .foregroundStyle(Color.quiet).frame(
            maxWidth: .infinity, minHeight: 43, alignment: .leading)
      }
      ForEach($model.barPrefs.devices) { $device in
        if device.id != devices.first?.id { Hairline().padding(.leading, 38) }
        let report = monitor.reports.first { $0.id == device.id }
        HStack(spacing: 12) {
          Badge(symbol: device.symbol, color: .green, size: 26)
          VStack(alignment: .leading, spacing: 2) {
            Text(device.name).fontWeight(.medium).lineLimit(1)
            if devices.filter({ $0.name == device.name }).count > 1 {
              Text(String(device.id.suffix(6))).font(.caption.monospaced()).foregroundStyle(
                .secondary)
            }
          }
          Spacer()
          let pinned = model.barPrefs.barDevices.contains { $0.id == device.id }
          Text(device.visible || pinned ? (report?.label ?? L("未连接")) : L("已关闭"))
            .foregroundStyle(Color.quiet).monospacedDigit()
          Button(L("移除"), systemImage: "minus.circle") {
            let id = device.id
            model.barPrefs.devices.removeAll { $0.id == id }
          }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary).help(L("移除设备"))
          Picker(L("显示方式"), selection: $device.text) {
            Text(L("图标")).tag(false)
            Text(L("文字")).tag(true)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 110).disabled(!pinned || model.barPrefs.presentation == .text)
          Toggle(L("菜单栏"), isOn: Binding(get: { pinned }, set: { model.barPrefs.setBatteryMenu(device.id, $0) }))
            .toggleStyle(.checkbox).accessibilityLabel(device.name + L(" 菜单栏"))
          Toggle(L("快捷面板"), isOn: Binding(get: { device.visible }, set: { model.barPrefs.setBatteryPanel(device.id, $0) }))
            .toggleStyle(.checkbox).accessibilityLabel(device.name + L(" 快捷面板"))
        }.frame(height: 43)
      }
    }
  }
}
