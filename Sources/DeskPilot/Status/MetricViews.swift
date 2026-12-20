import SwiftUI

extension Metric {
  var symbol: String {
    switch self {
    case .upload: return "arrow.up"
    case .download: return "arrow.down"
    case .memory: return "memorychip"
    case .cpu: return "cpu"
    case .gpu: return GraphicsCard.name
    case .disk: return "internaldrive"
    case .cpuTemp, .gpuTemp: return "thermometer.medium"
    case .power: return "bolt.fill"
    case .cost: return "yensign.circle.fill"
    }
  }
  var tint: Color {
    switch self {
    case .upload: return .blue
    case .download: return .pilot(0x009B86, 0x31CCAE)
    case .memory: return .purple
    case .cpu: return .pilot(0x3E62ED, 0x7592FF)
    case .gpu: return .pilot(0x078EBF, 0x42BCF0)
    case .disk: return .pilot(0x64748B, 0x9BADCA)
    case .cpuTemp: return .orange
    case .gpuTemp: return .pink
    case .power: return .orange
    case .cost: return .green
    }
  }
}

// A single template for the menu bar, the preview and the GPU badge.
// Keep the bracket, fan, vents and edge connector legible at 16 points.
enum GraphicsCard {
  static let name = "DeskPilot.GraphicsCard"
  static let image: NSImage = {
    let image = NSImage(size: NSSize(width: 18, height: 14), flipped: false) { _ in
      NSColor.black.setStroke()
      NSColor.black.setFill()
      let board = NSBezierPath(
        roundedRect: NSRect(x: 2.25, y: 3.15, width: 15, height: 9.3),
        xRadius: 1.5, yRadius: 1.5)
      board.lineWidth = 1.35
      board.stroke()
      let edges = NSBezierPath()
      edges.lineWidth = 1.45
      edges.lineCapStyle = .round
      edges.move(to: CGPoint(x: 0.8, y: 13))
      edges.line(to: CGPoint(x: 2.2, y: 13))
      edges.line(to: CGPoint(x: 2.2, y: 1))
      for y in [6.4, 9.2] {
        edges.move(to: CGPoint(x: 12, y: y))
        edges.line(to: CGPoint(x: 14.8, y: y))
      }
      edges.stroke()
      for rect in [
        NSRect(x: 5, y: 0.6, width: 5, height: 2.3),
        NSRect(x: 11.1, y: 0.6, width: 2, height: 2.3),
      ] {
        NSBezierPath(roundedRect: rect, xRadius: 0.4, yRadius: 0.4).fill()
      }
      let context = NSGraphicsContext.current!.cgContext
      context.saveGState()
      context.translateBy(x: 7, y: 7.8)
      for _ in 0..<4 {
        let blade = NSBezierPath()
        blade.move(to: .zero)
        blade.curve(
          to: CGPoint(x: 0, y: 3.25), controlPoint1: CGPoint(x: 2, y: 0.7),
          controlPoint2: CGPoint(x: 1.8, y: 3.25))
        blade.line(to: NSPoint(x: -1.3, y: 3))
        blade.close()
        blade.fill()
        context.rotate(by: .pi / 2)
      }
      NSBezierPath(ovalIn: NSRect(x: -0.9, y: -0.9, width: 1.8, height: 1.8)).fill()
      context.restoreGState()
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "显卡"
    return image
  }()
}

struct MetricGraph: View {
  let history: History
  let group: [Metric]
  var small = false
  var body: some View {
    Canvas { context, size in
      let data = group.flatMap { history.points[$0] ?? [] }
      guard let first = group.first, let high = data.map(\.value).max(),
        let low = data.map(\.value).min()
      else { return }
      let w = size.width - (small ? 0 : first == .cost ? 75 : 54)
      let inset: CGFloat = small ? 0 : 7
      let h = size.height - (small ? 0 : 37)
      context.translateBy(x: 0, y: inset)
      let span = max(first.network || first == .cost ? 0.001 : 1, high - low)
      let bottom = first.network || first == .disk ? 0 : max(0, floor(low - span * 0.16))
      let step = (high + span * 0.12 - bottom) / 3
      let top =
        first == .disk ? 100 : bottom + 3 * (first == .cost ? max(0.001, step) : max(1, ceil(step)))
      let y: (Double) -> CGFloat = { h * (1 - ($0 - bottom) / (top - bottom)) }
      if !small {
        for i in 0...3 {
          let v = bottom + (top - bottom) * Double(i) / 3
          var guide = Path()
          guide.move(to: CGPoint(x: 0, y: y(v)))
          guide.addLine(to: CGPoint(x: w, y: y(v)))
          context.stroke(
            guide, with: .color(.strokeLine), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
          let tick =
            first.network ? String(format: "%.3g", v / (high >= 1000 ? 1000 : 1)) : first.value(v)
          context.draw(
            Text(tick).font(.system(size: 10)).foregroundColor(.quiet),
            at: CGPoint(x: size.width, y: y(v)), anchor: .trailing)
        }
        for (i, label) in ["60 秒前", "30 秒前", "现在"].enumerated() {
          context.draw(
            Text(label).font(.system(size: 11)).foregroundColor(.quiet),
            at: CGPoint(x: w * CGFloat(i) / 2, y: h + 17),
            anchor: [UnitPoint.leading, .center, .trailing][i])
        }
      }
      for key in group {
        let pts = history.points[key] ?? []
        guard let start = pts.first, let last = pts.last else { continue }
        func position(_ p: History.Point) -> CGPoint {
          CGPoint(x: w * max(0, 1 - (history.now - p.time) / 60), y: y(p.value))
        }
        var path = Path()
        path.move(to: position(start))
        for point in pts.dropFirst() { path.addLine(to: position(point)) }
        var area = path
        area.addLine(to: CGPoint(x: position(last).x, y: h))
        area.addLine(to: CGPoint(x: position(start).x, y: h))
        area.closeSubpath()
        context.fill(
          area,
          with: .linearGradient(
            Gradient(colors: [key.tint.opacity(0.24), key.tint.opacity(0.01)]), startPoint: .zero,
            endPoint: CGPoint(x: 0, y: h)))
        context.stroke(
          path, with: .color(key.tint),
          style: StrokeStyle(lineWidth: small ? 1.4 : 2.2, lineCap: .round, lineJoin: .round))
        let end = position(last)
        let r: CGFloat = small ? 1.6 : 3
        context.fill(
          Path(ellipseIn: CGRect(x: end.x - r, y: end.y - r, width: r * 2, height: r * 2)),
          with: .color(key.tint))
      }
    }.accessibilityHidden(true)
  }
}

struct BarSettings: View {
  @ObservedObject var model: Model
  @ObservedObject var feed: StatusController
  private var p: BarPreferences { model.barPrefs }
  private var preview: some View {
    let count = p.enabled.count + p.visibleDevices.count
    let demo = count == 0
    var layout = p
    if demo { layout.enabled = Set(Metric.allCases) }
    let values = demo ? History.example : feed.history
    let images = StatusController.images(history: values, preferences: layout) + p.visibleDevices.map { device in
      let level = feed.batteries.reports.first { $0.id == device.id }?.level
      return StatusController.batteryImage(device, level: level, mode: p.width)
    }
    return VStack(spacing: 11) {
      HStack(spacing: 10) {
        Text("菜单栏预览").fontWeight(.semibold)
        Text(demo ? "示例 · 当前全部关闭" : "已显示 \(count) 项").foregroundStyle(Color.quiet)
        Spacer()
        Text("宽度").foregroundStyle(Color.quiet)
        Picker("菜单栏指标宽度", selection: $model.barPrefs.width) {
          ForEach(MetricWidth.allCases, id: \.self) { size in
            Text(size.title).tag(size)
          }
        }.labelsHidden().pickerStyle(.segmented).frame(width: 180)
          .help("对全部指标生效。紧凑随读数变化，舒适按 100% 预留空间，宽松增加间距。")
        Button("重置显示", systemImage: "arrow.counterclockwise") {
          model.barPrefs.resetDisplay()
        }.buttonStyle(.link).help("将全部指标恢复为图标和舒适宽度，保留已开启的项目")
      }.font(.system(size: 12.5))
      GeometryReader { geo in
        let padding: CGFloat = p.width == .comfortable ? StatusController.comfortablePadding : 6
        let width = images.reduce(CGFloat(32)) { $0 + $1.size.width + 2 * padding }
        HStack(spacing: 0) {
          Image(nsImage: DeskMark.menu).renderingMode(.template).frame(width: 32)
          ForEach(images.indices, id: \.self) { index in
            Image(nsImage: images[index]).renderingMode(.template).padding(.horizontal, padding)
          }
        }.foregroundStyle(Color.textInk).fixedSize().scaleEffect(
          min(1, (geo.size.width - 12) / width)
        )
        .position(x: geo.size.width / 2, y: geo.size.height / 2)
      }.frame(height: 38).background(
        Color.paper.opacity(0.87), in: RoundedRectangle(cornerRadius: 10)
      )
      .help("按住 ⌘ 拖动可排序，拖出菜单栏可关闭")
    }.padding(15).background(
      LinearGradient(
        colors: [.blue.opacity(0.10), .indigo.opacity(0.12)], startPoint: .leading,
        endPoint: .trailing), in: RoundedRectangle(cornerRadius: 16))
  }
  private func rows(_ metrics: [Metric]) -> some View {
    Box(inset: 17) {
      ForEach(metrics) { key in
        if key != metrics.first { Hairline().padding(.leading, 38) }
        HStack(spacing: 12) {
          Badge(symbol: key.symbol, color: key.tint, size: 26)
          Text(key.title).fontWeight(.medium).fixedSize()
          Spacer(minLength: 1)
          if p.enabled.contains(key) {
            if let read = feed.history.readings[key] {
              MetricGraph(history: feed.history, group: [key], small: true).frame(
                width: 110, height: 23)
              Text(
                key == .memory && p.gigabytes ? read.capacity?.amount ?? "—" : key.value(read.value)
              )
              .monospacedDigit().frame(width: 102, alignment: .trailing)
            } else {
              Text(
                feed.history.pending || key.network || key == .cpu
                  ? "采样中…" : feed.unavailable(key) + "  —"
              ).font(.callout)
                .foregroundStyle(Color.quiet)
            }
          } else {
            Text("已关闭").font(.callout).foregroundStyle(Color.quiet)
          }
          Picker(
            key.title + "标签",
            selection: Binding(
              get: { p.usesIcon(key) },
              set: { model.barPrefs.setIcon($0, for: key) }
            )
          ) {
            Text("图标").tag(true)
            Text("文字").tag(false)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 110)
          Toggle(
            key.title,
            isOn: Binding(
              get: { p.enabled.contains(key) },
              set: { on in
                if on {
                  model.barPrefs.enabled.insert(key)
                } else {
                  model.barPrefs.enabled.remove(key)
                }
              })
          ).toggleStyle(PilotSwitch()).padding(.leading, 6)
        }.frame(height: 43)
      }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      preview.padding(.top, 6)
      HStack {
        Text("网络").font(.sectionTitle)
        Spacer()
        Text("网速布局").font(.callout).foregroundStyle(Color.quiet)
        Picker("网速布局", selection: $model.barPrefs.split) {
          Text("合并显示").tag(false)
          Text("分开显示").tag(true)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 180)
      }.frame(height: 47)
      rows([.upload, .download])
      BatterySettings(model: model, monitor: feed.batteries)
      HStack {
        Text("资源占用").font(.sectionTitle)
        Spacer()
        Text("内存单位").font(.callout).foregroundStyle(Color.quiet)
        Picker("内存单位", selection: $model.barPrefs.gigabytes) {
          Text("百分比").tag(false)
          Text("已用 GB").tag(true)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 180)
      }.frame(height: 47)
      rows([.memory, .cpu, .gpu, .disk])
      Text("温度").font(.sectionTitle).frame(height: 43)
      rows([.cpuTemp, .gpuTemp])
      HStack {
        Text("用电").font(.sectionTitle)
        Spacer()
        Button("电价与用电统计", systemImage: "chevron.right") { model.show(.energy) }.buttonStyle(.link)
      }.frame(height: 43)
      rows([.power, .cost])
    }
  }
}
struct MetricPopover: View {
  @ObservedObject var feed: StatusController
  let group: [Metric]
  let interval: Int
  let open: () -> Void
  private var history: History { feed.history }
  private var key: Metric { group[0] }
  private var combined: Bool { group.count > 1 }

  @ViewBuilder private var current: some View {
    if combined {
      HStack {
        ForEach(group) { metric in
          VStack(alignment: .leading, spacing: 5) {
            Label(metric == .upload ? "上传" : "下载", systemImage: metric.symbol).foregroundStyle(
              metric.tint)
            Text(metric.value(history.readings[metric]?.value)).font(
              .system(size: 25, weight: .semibold)
            ).monospacedDigit()
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    } else {
      HStack {
        let reading = history.readings[key]
        Text(key.value(reading?.value)).font(
          .system(size: key.network || key == .cost ? 28 : 40, weight: .semibold)
        ).monospacedDigit()
        Spacer()
        VStack(alignment: .trailing, spacing: 6) {
          if let c = reading?.capacity {
            Text(c.description).font(.system(size: 15, weight: .semibold))
            Text(key == .disk ? c.name + " · 剩余 / 总容量" : "已用 / 总容量").lineLimit(1).foregroundStyle(
              Color.quiet)
          } else if let max = reading?.hottest {
            Text("当前传感器平均值").foregroundStyle(Color.quiet)
            Text("最高单点温度  " + key.value(max))
          } else if key == .power || key == .cost {
            Text(key == .power ? "Mac 整机功率" : "按当前功率估算")
            if let rate = feed.pricing.rate(at: Date()) {
              Text(String(format: "%.4g 元/度", rate))
            }
          } else if reading != nil {
            Text(key.network ? "活跃物理网卡合计" : "整机利用率").foregroundStyle(Color.quiet)
            Text("最近 60 秒").foregroundStyle(Color.quiet)
          }
        }
      }
    }
  }
  private func stat(_ title: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.callout).foregroundStyle(Color.quiet)
      Text(value).font(.system(size: 17, weight: .semibold)).monospacedDigit()
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  private var stats: some View {
    Box(inset: 15) {
      if combined {
        ForEach(group) { metric in
          HStack {
            Circle().fill(metric.tint).frame(width: 8, height: 8)
            Text(metric == .upload ? "上传" : "下载")
            Spacer()
            Text("均值").foregroundStyle(Color.quiet)
            Text(metric.value(history.average(metric))).monospacedDigit().frame(
              width: 85, alignment: .leading)
            Text("峰值").foregroundStyle(Color.quiet)
            Text(metric.value(history.peak(metric))).monospacedDigit().frame(
              width: 85, alignment: .leading)
          }.frame(height: 32)
        }
      } else {
        HStack(spacing: 18) {
          stat(key.thermal ? "近 60 秒平均温度" : "近 60 秒均值", key.value(history.average(key)))
          Divider().frame(height: 39)
          stat(key.thermal ? "近 60 秒平均温度峰值" : "近 60 秒峰值", key.value(history.peak(key)))
        }.frame(height: 65)
      }
    }
  }
  var body: some View {
    VStack(spacing: 18) {
      HStack {
        Badge(symbol: combined ? "arrow.up.arrow.down" : key.symbol, color: key.tint, size: 29)
        Text(combined ? "网络速度" : key.title).font(.system(size: 17, weight: .semibold))
        Spacer()
        Circle().fill(history.readings[key] == nil ? Color.orange : Color.green).frame(
          width: 6, height: 6)
        Text("每 \(interval) 秒刷新").font(.callout).foregroundStyle(Color.quiet)
      }
      current.frame(height: 59)
      if feed.tracking && (key == .power || key == .cost) {
        let day = feed.energy.days[Calendar.current.startOfDay(for: Date())]
        HStack {
          Text("今日已记录")
          Spacer()
          Text(day?.usage ?? "—")
          Text(EnergyDay.money(day?.charge)).foregroundStyle(Color.action)
        }.monospacedDigit()
      }
      if history.readings[key] == nil {
        Text(history.pending || key.network || key == .cpu ? "正在获取读数…" : feed.unavailable(key))
          .foregroundStyle(Color.quiet).frame(
            height: 145)
      } else {
        MetricGraph(history: history, group: group).frame(height: 145)
          .overlay(alignment: .topTrailing) {
            if key.network {
              Text((group.compactMap { history.peak($0) }.max() ?? 0) >= 1000 ? "MB/s" : "KB/s")
                .font(.caption2).foregroundStyle(Color.quiet).offset(y: -16)
            }
          }
      }
      stats
      Button(action: open) {
        HStack {
          Label(key == .power || key == .cost ? "电价与用电统计" : "菜单栏增强设置", systemImage: "gearshape")
          Spacer()
          Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.quiet)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
    }.padding(21).frame(width: 420).fixedSize(horizontal: false, vertical: true).font(
      .system(size: 13)
    ).foregroundStyle(Color.textInk).background(Color.canvas)
  }
}
