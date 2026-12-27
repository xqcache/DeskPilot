import Charts
import SwiftUI

struct EnergyBin: Identifiable {
  let id: Int
  let label: String
  let start: Date
  var total = EnergyDay()
  static func series(
    _ history: EnergyHistory, period: EnergyPeriod, now: Date, calendar: Calendar = .current
  ) -> [Self] {
    var cal = calendar
    cal.firstWeekday = 2
    guard let range = cal.dateInterval(of: period.component, for: now) else { return [] }
    let step: Calendar.Component = period == .today ? .hour : period == .year ? .month : .day
    var bins = [Self]()
    var start = range.start
    while start < range.end {
      let name: String
      switch period {
      case .today: name = String(format: "%02d:00", cal.component(.hour, from: start))
      case .week: name = [L("周一"), L("周二"), L("周三"), L("周四"), L("周五"), L("周六"), L("周日")][bins.count % 7]
      case .month: name = L("\(cal.component(.day, from: start))日")
      case .year: name = L("\(cal.component(.month, from: start))月")
      }
      bins.append(Self(id: bins.count, label: name, start: start))
      guard let next = cal.date(byAdding: step, value: 1, to: start), next > start else { break }
      start = next
    }
    let data = period == .today ? history.hours : history.days
    for (time, entry) in data where time >= range.start && time < range.end && time <= now {
      if let i = bins.lastIndex(where: { $0.start <= time }) { bins[i].total.add(entry) }
    }
    return bins
  }
}

struct EnergyChart: View {
  let history: EnergyHistory
  let period: EnergyPeriod
  let now: Date
  private enum Kind: String, CaseIterable {
    case usage = "用电量"
    case cost = "电费"
    case power = "平均功率"
    var tint: Color { self == .usage ? .teal : self == .cost ? .green : .orange }
    func reading(_ item: EnergyDay) -> Double? {
      guard item.seconds > 0 else { return nil }
      switch self {
      case .usage: return item.kWh
      case .power: return item.meanWatts
      case .cost: return item.charge
      }
    }
    func text(_ item: EnergyDay) -> String {
      guard reading(item) != nil else { return item.seconds > 0 ? L("未计价") : L("暂无记录") }
      switch self {
      case .usage: return item.usage
      case .power: return Metric.power.value(item.meanWatts)
      case .cost: return EnergyDay.money(item.charge) + (item.partial ? L("（部分计价）") : "")
      }
    }
  }
  @State private var kind = Kind.usage
  @State private var hover: Int?
  private struct Point: Identifiable {
    let id: Int
    let value: Double
    let segment: Int
    let label: String
  }
  var body: some View {
    let bins = EnergyBin.series(history, period: period, now: now)
    let small = kind == .usage && (bins.compactMap { kind.reading($0.total) }.max() ?? 1) < 1
    let unit = kind == .power ? "W" : kind == .cost ? L("元") : small ? "Wh" : L("度")
    let active = hover.flatMap { bins.indices.contains($0) ? bins[$0] : nil }
    return Box {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Text(L("用电趋势")).font(.sectionTitle)
          Text(unit).foregroundStyle(Color.quiet)
          Spacer()
          Picker(L("趋势指标"), selection: $kind) {
            ForEach(Kind.allCases, id: \.self) { item in Text(item.rawValue.uiText).tag(item) }
          }.labelsHidden().pickerStyle(.segmented).fixedSize()
        }
        if bins.contains(where: { kind.reading($0.total) != nil }) {
          graph(bins, scale: small ? 1000 : 1, active: active)
            .frame(height: 155)
          HStack {
            Text(active.map { $0.label + "  ·  " + kind.text($0.total) } ?? L("移动指针查看各时段读数"))
            Spacer()
            Text(L("未记录的时段留空"))
          }.monospacedDigit().foregroundStyle(Color.quiet).font(.callout)
        } else {
          Text(kind == .cost ? L("所选时段暂无计价记录") : L("所选时段暂无用电记录"))
            .foregroundStyle(Color.quiet).frame(maxWidth: .infinity, minHeight: 64)
        }
      }.padding(.vertical, 17)
    }.onChange(of: period) { _, _ in hover = nil }
  }
  private func graph(_ bins: [EnergyBin], scale: Double, active: EnergyBin?) -> some View {
    var points = [Point]()
    var segment = 0
    for bin in bins {
      guard let value = kind.reading(bin.total) else {
        segment += 1
        continue
      }
      points.append(Point(id: bin.id, value: value * scale, segment: segment, label: bin.label))
    }
    let stride = period == .today ? 3 : period == .month ? 4 : 1
    let labels = bins.filter { $0.id % stride == 0 }.map(\.id)
    return Chart {
      if let active {
        RuleMark(x: .value(L("时间"), active.id)).foregroundStyle(Color.secondary.opacity(0.4))
      }
      ForEach(points) { p in
        if kind == .usage {
          RectangleMark(
            xStart: .value(L("开始"), Double(p.id) - 0.31),
            xEnd: .value(L("结束"), Double(p.id) + 0.31),
            yStart: .value(L("基线"), 0.0), yEnd: .value(L("用电量"), p.value)
          ).cornerRadius(4).foregroundStyle(kind.tint)
            .opacity(active == nil || active?.id == p.id ? 1 : 0.52)
            .accessibilityLabel(p.label)
        } else {
          LineMark(
            x: .value(L("时间"), p.id), y: .value(kind.rawValue.uiText, p.value),
            series: .value(L("分段"), p.segment)
          ).foregroundStyle(kind.tint)
            .lineStyle(StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
            .accessibilityLabel(p.label)
          PointMark(x: .value(L("时间"), p.id), y: .value(kind.rawValue.uiText, p.value))
            .foregroundStyle(kind.tint).symbolSize(active?.id == p.id ? 64 : 24)
            .accessibilityLabel(p.label)
        }
      }
    }
    .chartLegend(.hidden)
    .chartXScale(domain: -0.5...(Double(bins.count) - 0.5))
    .chartYScale(domain: 0...max(0.000001, (points.map(\.value).max() ?? 0) * 1.13))
    .chartXAxis {
      AxisMarks(values: labels) { value in
        if let i = value.as(Int.self), bins.indices.contains(i) {
          AxisValueLabel(centered: false, anchor: .top) { Text(bins[i].label) }
        }
      }
    }
    .chartYAxis {
      AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
        AxisValueLabel()
      }
    }
    .chartOverlay { proxy in
      GeometryReader { geo in
        Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
          guard case .active(let p) = phase, let plot = proxy.plotFrame,
            geo[plot].contains(p), let x: Double = proxy.value(atX: p.x - geo[plot].minX)
          else {
            hover = nil
            return
          }
          hover = Int(x.rounded())
        }
      }
    }
  }
}
