import SwiftUI

private struct DriveChooser: View {
  @ObservedObject var monitor: DriveMonitor
  let toggle: (DriveDevice) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if monitor.reports.isEmpty {
        Text(monitor.loading ? L("正在查找硬盘…") : monitor.failed ? L("读取失败，请刷新") : L("未找到可识别的物理硬盘"))
          .foregroundStyle(Color.dashboardNote).frame(minHeight: 38)
      }
      ForEach(monitor.reports) { report in
        let device = report.device
        let enabled = monitor.devices.contains { $0.id == device.id && $0.visible }
        Button { toggle(device) } label: {
          HStack(spacing: 9) {
            Image(systemName: device.symbol).foregroundStyle(Metric.disk.tint).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
              Text(device.name).fontWeight(.medium).lineLimit(1)
              let duplicate = monitor.reports.filter { $0.device.name == device.name }.count > 1
              Text((device.external ? L("外置") : L("内置")) + " · " + DriveReport.space(report.size)
                   + (duplicate ? " · " + device.id.prefix(6) : ""))
                .font(.caption).foregroundStyle(Color.dashboardNote)
            }
            Spacer()
            Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
              .font(.system(size: 17)).foregroundColor(enabled ? .blue : .secondary)
          }.frame(height: 38).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(device.name).accessibilityValue(enabled ? L("已显示") : L("未显示"))
      }
      Text(L("勾选后在磁盘详情中显示，每 30 秒刷新。"))
        .font(.caption).foregroundStyle(Color.dashboardNote)
      if DriveProbe.smartctl == nil {
        Text(L("读取温度需要 smartmontools。未安装时仍可查看容量。"))
          .font(.caption).foregroundStyle(Color.dashboardNote)
      }
    }.onAppear { monitor.browse(true) }.onDisappear { monitor.browse(false) }
  }
}

struct DriveSettings: View {
  @ObservedObject var model: Model
  @ObservedObject var monitor: DriveMonitor
  @State private var adding = false

  var body: some View {
    HStack {
      Text(L("硬盘温度")).font(.sectionTitle)
      Spacer()
      Button(L("选择硬盘"), systemImage: "plus") { adding = true }
        .buttonStyle(InlineAction()).popover(isPresented: $adding) {
          VStack(spacing: 12) {
            HStack {
              Text(L("选择硬盘")).font(.headline)
              Spacer()
              Button(L("刷新"), systemImage: "arrow.clockwise") { monitor.refresh() }
                .buttonStyle(.borderless).disabled(monitor.loading)
            }
            ScrollView {
              DriveChooser(monitor: monitor, toggle: model.statusController.toggleDrive)
            }.frame(height: min(330, 75 + 46 * CGFloat(max(1, monitor.reports.count))))
            Button(L("完成")) { adding = false }
          }.padding(16).frame(width: 350)
        }
    }.frame(height: 44)
    Box(inset: 17) {
      if model.barPrefs.drives.isEmpty {
        Label(L("选择要在磁盘面板显示的内置或外置硬盘。"), systemImage: "externaldrive")
          .foregroundStyle(Color.quiet).frame(maxWidth: .infinity, minHeight: 43, alignment: .leading)
      }
      ForEach($model.barPrefs.drives) { $drive in
        if drive.id != model.barPrefs.drives.first?.id { Hairline().padding(.leading, 38) }
        let report = monitor.report(drive.id)
        HStack(spacing: 12) {
          Badge(symbol: drive.symbol, color: Metric.disk.tint, size: 26)
          VStack(alignment: .leading, spacing: 2) {
            Text(drive.name).fontWeight(.medium).lineLimit(1)
            Text(drive.external ? L("外置") : L("内置")).font(.caption).foregroundStyle(.secondary)
          }
          Spacer()
          Text(drive.visible ? report?.degrees ?? (monitor.loading ? L("读取中") : L("未连接")) : L("已关闭"))
            .monospacedDigit().foregroundStyle(Color.quiet)
          Button(L("移除"), systemImage: "minus.circle") {
            let id = drive.id
            model.barPrefs.drives.removeAll { $0.id == id }
          }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary).help(L("移除硬盘"))
          Toggle(L("菜单栏"), isOn: $drive.inBar).toggleStyle(.checkbox).disabled(!drive.visible)
            .help(L("单独在菜单栏显示此硬盘的温度"))
          Toggle(drive.name, isOn: $drive.visible).toggleStyle(PilotSwitch())
            .help(L("在磁盘详情中显示并监测此硬盘"))
        }.frame(height: 49)
      }
    }
  }
}

struct DriveCard: View {
  @ObservedObject var monitor: DriveMonitor
  let toggle: (DriveDevice) -> Void
  let open: () -> Void
  @State private var choosing = false

  private func row(_ device: DriveDevice) -> some View {
    let report = monitor.report(device.id)
    let health = report?.healthy
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Image(systemName: device.symbol).foregroundStyle(Metric.disk.tint)
        Text(device.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 4)
        Text(report?.degrees ?? "—").font(.system(size: 16, weight: .semibold)).monospacedDigit()
      }
      HStack(spacing: 5) {
        Text(device.external ? L("外置") : L("内置"))
        if let report {
          if let used = report.usedPercent, let total = report.capacity, let free = report.free {
            Text(L("· 已用 ") + String(format: "%.0f%%", used))
            Text(DriveReport.space(total - free) + " / " + DriveReport.space(total))
          } else { Text("· " + DriveReport.space(report.size)) }
          Spacer(minLength: 0)
          Circle().fill(health == true ? Color.green : health == false ? .red : .gray).frame(width: 6, height: 6)
          Text(health == true ? L("正常") : health == false ? L("告警") : L("未知")).help(L("SMART 健康状态"))
        } else {
          Text(monitor.loading ? L("· 读取中") : monitor.failed ? L("· 读取失败") : L("· 未连接"))
        }
      }.font(.system(size: 11)).foregroundStyle(Color.dashboardNote).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.8)
      if let used = report?.usedPercent {
        DashboardBar(value: used, tint: Metric.disk.tint).frame(height: 5)
      }
    }.help(device.name + " · " + (report?.degrees ?? L("未连接")))
  }

  var body: some View {
    let visible = monitor.devices.filter(\.visible)
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        Text(L("硬盘温度")).fontWeight(.semibold)
        Spacer()
        if !visible.isEmpty || choosing {
          Button { monitor.refresh() } label: { Image(systemName: "arrow.clockwise") }
            .disabled(monitor.loading).help(L("刷新硬盘")).accessibilityLabel(L("刷新硬盘"))
        }
        Button(choosing ? L("完成") : L("选择硬盘")) { choosing.toggle() }.buttonStyle(DashboardAction())
        Button(action: open) { Image(systemName: "gearshape") }.help(L("菜单栏增强设置"))
      }.buttonStyle(.plain)
      if choosing {
        DriveChooser(monitor: monitor, toggle: toggle)
      } else if visible.isEmpty {
        Text(L("选择要查看温度、容量和健康状态的硬盘。")).foregroundStyle(Color.dashboardNote)
      } else {
        ForEach(visible) { device in
          if device.id != visible.first?.id { Divider() }
          row(device)
        }
        if visible.contains(where: { monitor.report($0.id).map { $0.temperature == nil } == true }) {
          Text(DriveProbe.smartctl == nil ? L("读取温度需要安装 smartmontools。") : L("— 表示硬盘休眠或暂未提供温度。"))
            .font(.caption).foregroundStyle(Color.dashboardNote)
        }
      }
    }.dashboardCard()
  }
}
