import SwiftUI

private extension View {
  func metricSource(_ key: Metric) -> some View {
    background {
      GeometryReader { proxy in
        let frame = proxy.frame(in: .named("dashboardControls"))
        Color.clear.preference(key: MetricRowPositions.self, value: [key: frame.midY])
      }
    }
  }
}

struct QuickMetrics: View {
  @ObservedObject var model: Model
  @ObservedObject var feed: StatusController
  @Binding var selected: [Metric]

  private var prefs: BarPreferences { model.barPrefs }
  private var readings: [Metric: Reading] { feed.dashboardHistory.readings }
  private let gauges = DashboardSelection.gauges
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private let names = ["CPU", "GPU", L("内存"), L("磁盘")]
  private func select(_ key: Metric) {
    guard StatusController.gauges.contains(key) || prefs.enabled.contains(key) || (prefs.recording && (key == .cost || key == .power))
    else {
      model.show(.status)
      return
    }
    let group = prefs.displayGroup(for: key)
    selected = selected == group ? [] : group
  }

  private func subtitle(_ key: Metric) -> String {
    if readings[key] == nil { return feed.dashboardHistory.pending || key == .cpu ? L("采样中") : L("暂无读数") }
    if key == .disk {
      guard let hottest = feed.drives.hottest else { return L("剩余") }
      return (feed.drives.devices.filter(\.visible).count > 1 ? L("最高", compact: true) : "") + hottest.degrees
    }
    if key == .memory { return readings[key]?.capacity?.amount ?? L("已用") }
    let thermal: Metric = key == .cpu ? .cpuTemp : .gpuTemp
    if let sample = readings[thermal] { return thermal.value(sample.value) }
    return L("使用率")
  }

  private func gauge(_ index: Int) -> some View {
    let key = gauges[index]
    let value = readings[key]?.value
    return Button {
      select(key)
    } label: {
      VStack(spacing: 2) {
        ZStack {
          let arc = Circle().trim(from: 0, to: 0.76)
          let stroke = StrokeStyle(lineWidth: 5, lineCap: .round)
          arc.stroke(.secondary.opacity(0.18), style: stroke).rotationEffect(.degrees(133.2))
          Circle().trim(from: 0, to: CGFloat(min(100, max(0, value ?? 0))) * 0.0076)
            .stroke(key.tint, style: stroke).rotationEffect(.degrees(133.2))
          VStack(spacing: 1) {
            DashboardNumber(metric: key, value: value, size: 17)
            Text(subtitle(key)).font(.system(size: 10)).foregroundStyle(Color.dashboardNote)
              .lineLimit(1).minimumScaleFactor(0.8)
          }.frame(width: 51).offset(y: 3)
        }.frame(width: 62, height: 60)
        Text(names[index]).font(.system(size: 12, weight: .medium))
      }.frame(maxWidth: .infinity).padding(.vertical, 6)
        .background(
          Color.primary.opacity(0.045),
          in: RoundedRectangle(cornerRadius: 14)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 14).stroke(
            Color.primary.opacity(0.07)))
    }.buttonStyle(.plain)
      .accessibilityLabel(names[index])
      .accessibilityValue(key.value(value) + " " + subtitle(key))
      .help(key == .disk ? diskHelp : key.title).metricSource(key)
  }

  private var diskHelp: String {
    guard let report = feed.drives.hottest else { return Metric.disk.title }
    return Metric.disk.title + " · " + report.device.name + " " + report.degrees
  }

  private func indicator(_ key: Metric) -> some View {
    Button {
      select(key)
    } label: {
      HStack(spacing: 2) {
        if key != .cost { Image(systemName: key.symbol).foregroundStyle(key.tint) }
        if key == .cost && feed.tracking {
          let day = feed.energy.days[Calendar.current.startOfDay(for: Date())]
          Text(L("今日 ") + EnergyDay.money(day?.charge))
        } else {
          Text(key.value(readings[key]?.value))
        }
      }.padding(.vertical, 5).padding(.horizontal, 3)
        .background(
          key.tint.opacity(selected.contains(key) ? 0.16 : 0),
          in: RoundedRectangle(cornerRadius: 7))
    }.buttonStyle(.plain).help(key.title).metricSource(key)
  }

  var body: some View {
    VStack(spacing: 6) {
      HStack(spacing: 6) {
        ForEach(gauges.indices, id: \.self) { gauge($0) }
      }
      .overlay {
        if let key = selected.first, let index = gauges.firstIndex(of: key) {
          GeometryReader { proxy in
            let stride = (proxy.size.width + 6) / CGFloat(gauges.count)
            RoundedRectangle(cornerRadius: 14)
              .fill(key.tint.opacity(0.09))
              .strokeBorder(key.tint.opacity(0.6))
              .frame(width: stride - 6)
              .offset(x: CGFloat(index) * stride)
              .animation(reduceMotion ? nil : DashboardSelection.slide, value: index)
          }.allowsHitTesting(false)
        }
      }
      let live = [Metric.download, .upload, .power, .cost].filter { prefs.sampled.contains($0) }
      let temps = [Metric.cpuTemp, .gpuTemp].filter {
        prefs.enabled.contains($0) && !prefs.enabled.contains($0 == .cpuTemp ? .cpu : .gpu)
      }
      if !live.isEmpty {
        HStack(spacing: 3) {
          ForEach(live) { key in
            if key != live.first { Spacer(minLength: 1); if !key.network { Divider().frame(height: 13); Spacer(minLength: 1) } }
            indicator(key)
          }
        }.font(.system(size: 11.5, weight: .medium)).monospacedDigit().lineLimit(1)
          .minimumScaleFactor(0.75)
      }
      if !temps.isEmpty {
        HStack {
          ForEach(temps) { key in
            Text(key == .cpuTemp ? "CPU" : "GPU")
            indicator(key)
          }
        }.font(.caption)
      }

    }
  }
}

struct QuickBatteries: View {
  @ObservedObject var model: Model
  @ObservedObject var monitor: BatteryMonitor
  private var devices: [BatteryDevice] { model.barPrefs.visibleDevices }
  @State private var choosing = false
  let configure: () -> Void
  @State private var expanded = true

  var body: some View {
    VStack(spacing: 8) {
      HStack {
        Image(systemName: "wave.3.right").foregroundStyle(.cyan)
        Text(L("蓝牙设备", compact: true)).fontWeight(.semibold)
        Spacer()
        if !devices.isEmpty && !choosing {
          let connected = devices.filter { device in monitor.reports.contains { $0.id == device.id } }
          Button { expanded.toggle() } label: {
            HStack {
              Text(L("已连接 \(connected.count) 台"))
              Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.caption)
            }.foregroundStyle(Color.dashboardNote)
          }.buttonStyle(.plain)
        }
        Button(choosing ? L("完成") : L("选择设备")) {
          choosing.toggle()
          expanded = true
        }.buttonStyle(DashboardAction())
      }.frame(height: 24).contextMenu {
        Button(L("刷新电量")) { monitor.refresh() }
        Button(L("管理设备"), action: configure)
      }
      if choosing {
        BatteryPanelChooser(model: model, monitor: monitor)
      } else if expanded {
        ForEach(devices) { device in
          let report = monitor.reports.first { $0.id == device.id }
          HStack(spacing: 9) {
            Image(systemName: device.symbol).frame(width: 25, height: 25).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            Text(device.name).lineLimit(1)
            Spacer()
            Text(report?.label ?? L("未连接")).monospacedDigit().foregroundStyle(Color.dashboardNote)
            if let level = report?.level {
              HStack(spacing: 1) {
                RoundedRectangle(cornerRadius: 3).strokeBorder(.secondary)
                  .frame(width: 22, height: 10)
                  .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1).fill(level < 15 ? Color.orange : Metric.cpu.tint)
                      .frame(width: CGFloat(level) * 0.18, height: 6).padding(.leading, 2)
                  }
                Capsule().fill(.secondary).frame(width: 2, height: 4)
              }
            }
          }.frame(height: 27).help(report?.detail ?? device.name)
        }
      }
    }
  }
}

private struct BatteryPanelChooser: View {
  @ObservedObject var model: Model
  @ObservedObject var monitor: BatteryMonitor

  var body: some View {
    let saved = model.barPrefs.devices
    let fresh = monitor.reports.filter { report in
      report.level != nil && !saved.contains { $0.id == report.id }
    }
    let choices = saved + fresh.map(\.device)
    VStack(alignment: .leading, spacing: 6) {
      ForEach(choices) { device in
        let report = monitor.reports.first { $0.id == device.id }
        let selected = saved.contains { $0.id == device.id && $0.visible }
        Button {
          if saved.contains(where: { $0.id == device.id }) {
            model.barPrefs.setBatteryPanel(device.id, !selected)
          } else if let report {
            model.barPrefs.addBattery(report)
          }
        } label: {
          HStack {
            Image(systemName: device.symbol).frame(width: 24)
            Text(device.name).lineLimit(1)
            if choices.filter({ $0.name == device.name }).count > 1 {
              Text(device.id.suffix(6)).font(.caption.monospaced())
            }
            Spacer()
            Text(report?.label ?? L("未连接")).monospacedDigit()
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
          }.frame(height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(device.name).accessibilityValue(selected ? L("已显示") : L("未显示"))
      }
      HStack {
        Text(choices.isEmpty ? (monitor.loading ? L("正在查找设备…") : L("未发现上报电量的设备")) : L("仅选择快捷面板显示的设备"))
          .foregroundStyle(Color.dashboardNote).font(.caption)
        Spacer()
        Button(L("刷新")) { monitor.refresh() }.disabled(monitor.loading)
        Button(L("管理设备")) { model.show(.status) }
      }.buttonStyle(InlineAction())
    }
    .onAppear { if !model.smoke { monitor.browse(true) } }
    .onDisappear { if !model.smoke { monitor.browse(false) } }
  }
}
