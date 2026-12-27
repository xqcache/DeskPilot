import SwiftUI

struct EnergySettings: View {
  @ObservedObject var model: Model
  @ObservedObject var feed: StatusController
  @State private var editing = false
  @State private var period = EnergyPeriod.week
  private var prefs: BarPreferences { model.barPrefs }
  private var tariff: EnergyTariff { prefs.pricing }
  private var days: [Date: EnergyDay] { feed.energy.days }

  private func value(_ title: String, _ number: String, _ symbol: String, _ tint: Color)
    -> some View
  {
    HStack(spacing: 10) {
      Badge(symbol: symbol, color: tint, size: 31)
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.callout).foregroundStyle(Color.quiet)
        Text(number).font(.system(size: 18, weight: .semibold)).monospacedDigit()
          .lineLimit(1).minimumScaleFactor(0.75)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  private var live: some View {
    let watts = feed.history.readings[.power]?.value
    let price = tariff.rate(at: Date())
    let rate = price.map { String(format: L("%.4g 元/度"), $0) } ?? L("未设置")
    let current = tariff.split ? (tariff.isValley(Date()) ? L("谷时电价") : L("峰时电价")) : L("统一电价")
    return Box {
      HStack(spacing: 12) {
        value(L("系统总功率"), Metric.power.value(watts), "bolt.fill", .orange)
        value(
          L("实时电费"), Metric.cost.value(watts.flatMap { tariff.hourly(watts: $0, at: Date()) }),
          "yensign.circle.fill", .green)
        value(current, rate, "clock.fill", .indigo)
        Button(L("设置电价")) { editing = true }.buttonStyle(Pill(small: true))
      }.frame(height: 79)
      Hairline()
      HStack {
        Caption(title: L("记录用电与电费"), note: L("仅在开启后按采样记录，关闭后保留已有统计。"))
        Spacer()
        Toggle(
          L("记录用电与电费"),
          isOn: Binding(get: { prefs.recording }, set: { model.barPrefs.recordEnergy = $0 })
        )
        .toggleStyle(PilotSwitch())
      }.frame(height: 65)
    }
  }
  private func summary(at date: Date) -> some View {
    let current = EnergySummary(days, period: period, now: date)
    let total = current.total
    return VStack(alignment: .leading, spacing: 13) {
      HStack {
        Text(L("费用概览")).font(.sectionTitle)
        Spacer()
        Text(L("本周从周一开始")).font(.callout).foregroundStyle(Color.quiet)
      }
      HStack(spacing: 10) {
        ForEach(EnergyPeriod.allCases, id: \.self) { p in
          let data = EnergySummary(days, period: p, now: date)
          let selected = period == p
          Button {
            period = p
          } label: {
            VStack(alignment: .leading, spacing: 7) {
              HStack {
                Text(p.rawValue.uiText).foregroundStyle(selected ? Color.textInk : .quiet)
                Spacer()
                if selected {
                  Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.action)
                }
              }
              Text(EnergyDay.money(data.total.charge)).font(.system(size: 20, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
              Text(data.count == 0 ? L("尚无记录") : data.total.usage).font(.callout).foregroundStyle(
                Color.quiet)
            }.monospacedDigit().padding(14).frame(maxWidth: .infinity, alignment: .leading)
              .background(
                selected ? Color.action.opacity(0.09) : Color.paper,
                in: RoundedRectangle(cornerRadius: 14)
              )
              .overlay(
                RoundedRectangle(cornerRadius: 14).stroke(selected ? Color.action : .strokeLine))
          }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      Box {
        HStack(spacing: 12) {
          value(L("日均电费"), EnergyDay.money(current.daily), "calendar", .blue)
          value(L("平均功率"), Metric.power.value(total.meanWatts), "waveform.path.ecg", .teal)
          value(
            L("峰值功率"), Metric.power.value(total.seconds > 0 ? total.peakWatts : nil), "bolt.fill",
            .orange)
          value(L("记录时长"), duration(total.seconds), "timer", .indigo)
        }.frame(height: 77)
      }
      Text(L("\(period.rawValue.uiText)记录 \(current.count) 天，计价 \(current.pricedDays) 天。日均电费只计算有计价记录的日期。"))
        .font(.callout).foregroundStyle(Color.quiet)
      if total.partial { Text(L("部分时段没有电价，费用仅包含已计价时段。")).foregroundStyle(.orange).font(.callout) }
    }
  }
  private func duration(_ seconds: Double) -> String {
    if seconds == 0 { return "—" }
    if seconds < 60 { return L("\(Int(seconds)) 秒") }
    if seconds < 3600 { return L("\(Int(seconds/60)) 分钟") }
    return String(format: L("%.1f 小时"), seconds / 3600)
  }
  private var daily: some View {
    let dates = days.keys.sorted(by: >)
    let maximum = max(days.values.map(\.kWh).max() ?? 0, 0.000001)
    return VStack(alignment: .leading, spacing: 10) {
      Text(L("每日明细")).font(.sectionTitle)
      if dates.isEmpty {
        Box {
          Text(prefs.recording ? L("等待有效的功率采样…") : L("开启「记录用电与电费」后，这里会显示每日用电量和费用。"))
            .foregroundStyle(Color.quiet).frame(maxWidth: .infinity, minHeight: 68)
        }
      } else {
        LazyVStack(spacing: 0) {
          ForEach(dates, id: \.self) { date in
            if let row = days[date] {
              HStack {
                Text(date.formatted(.dateTime.year().month().day())).frame(
                  width: 137, alignment: .leading)
                GeometryReader { g in
                  Capsule().fill(Color.soft).overlay(alignment: .leading) {
                    Capsule().fill(Color.teal).frame(width: g.size.width * row.kWh / maximum)
                  }
                }.frame(height: 6)
                Text(row.usage).frame(width: 116, alignment: .trailing)
                Text(duration(row.seconds)).frame(width: 96, alignment: .trailing).foregroundStyle(
                  Color.quiet)
                Text(EnergyDay.money(row.charge)).frame(width: 105, alignment: .trailing)
              }.frame(height: 42).monospacedDigit()
              if date != dates.last { Hairline() }
            }
          }
        }.padding(.horizontal, 17).background(Color.paper, in: RoundedRectangle(cornerRadius: 14))
      }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      live
      if feed.storageIssue { Text(L("本机统计数据库读写失败，请检查可用磁盘空间和目录权限。")).foregroundStyle(.orange) }
      if prefs.sampled.contains(.power) && !feed.history.pending
        && feed.history.readings[.power] == nil
      {
        Text(Metric.power.unavailable + L(" 暂停累计，直到恢复有效读数。")).foregroundStyle(.orange)
      }
      if !tariff.valid {
        Text(L("还未填写电价。开启统计后可先记录用电量，设置单价后开始计费。")).foregroundStyle(Color.quiet).font(.callout)
      }
      TimelineView(.everyMinute) { context in
        VStack(alignment: .leading, spacing: 14) {
          summary(at: context.date)
          EnergyChart(history: feed.energy, period: period, now: context.date)
        }
      }
      daily
      Text(L("按 Mac 整机功率估算，不含外接显示器等独立供电设备。休眠和无读数时不累计。历史数据只保存在本机。"))
        .font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
    }.padding(.top, 14)
      .onAppear { if !model.smoke { feed.loadRecordedDays() } }
      .sheet(isPresented: $editing) {
        EnergyRateEditor(tariff: tariff) { model.barPrefs.tariff = $0 }
      }
  }
}

struct EnergyRateEditor: View {
  @State private var split: Bool
  @State private var flat: String
  @State private var peak: String
  @State private var valley: String
  @State private var start: Date
  @State private var end: Date
  let save: (EnergyTariff) -> Void
  @Environment(\.dismiss) private var dismiss
  init(tariff: EnergyTariff, save: @escaping (EnergyTariff) -> Void) {
    self.save = save
    _split = State(initialValue: tariff.split)
    _flat = State(initialValue: tariff.flat.map { String($0) } ?? "")
    _peak = State(initialValue: tariff.peak.map { String($0) } ?? "")
    _valley = State(initialValue: tariff.valley.map { String($0) } ?? "")
    func date(_ minute: Int) -> Date {
      Calendar.current.date(
        from: DateComponents(year: 2024, month: 1, day: 15, hour: minute / 60, minute: minute % 60))
        ?? Date()
    }
    _start = State(initialValue: date(tariff.start))
    _end = State(initialValue: date(tariff.end))
  }
  private var result: EnergyTariff {
    func minutes(_ d: Date) -> Int {
      Calendar.current.component(.hour, from: d) * 60 + Calendar.current.component(.minute, from: d)
    }
    func price(_ s: String) -> Double? {
      guard let n = Double(s.trimmed.replacingOccurrences(of: ",", with: ".")), n.isFinite, n >= 0,
        n < 10000
      else { return nil }
      return n
    }
    return EnergyTariff(
      split: split, flat: price(flat), peak: price(peak), valley: price(valley),
      start: minutes(start), end: minutes(end))
  }
  private func rate(_ title: String, _ text: Binding<String>) -> some View {
    HStack {
      Text(title)
      Spacer()
      TextField(L("填写单价"), text: text).multilineTextAlignment(.trailing).frame(width: 110)
      Text(L("元/度")).foregroundStyle(Color.quiet)
    }.frame(height: 48)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(L("设置电价")).font(.title3.bold())
      Picker(L("计费方式"), selection: $split) {
        Text(L("统一电价")).tag(false)
        Text(L("峰谷电价")).tag(true)
      }.labelsHidden().pickerStyle(.segmented)
      Box {
        if split {
          rate(L("峰时单价"), $peak)
          Hairline()
          rate(L("谷时单价"), $valley)
          Hairline()
          HStack {
            Text(L("谷时区间"))
            Spacer()
            DatePicker(L("谷时开始"), selection: $start, displayedComponents: .hourAndMinute)
              .labelsHidden()
            Text(L("至"))
            DatePicker(L("谷时结束"), selection: $end, displayedComponents: .hourAndMinute).labelsHidden()
          }.frame(height: 54)
        } else {
          rate(L("每度电价"), $flat)
        }
      }
      if split {
        Text(result.start == result.end ? L("起止时间不能相同。") : L("按本地时间每天重复，谷时可跨午夜，其余时间使用峰时单价。"))
          .foregroundStyle(result.start == result.end ? Color.orange : Color.quiet).font(.callout)
      }
      Text(L("保存后对新采样生效，已记录的费用保持不变。")).foregroundStyle(Color.quiet).font(.callout)
      HStack {
        Spacer()
        Button(L("取消")) { dismiss() }.buttonStyle(Pill()).keyboardShortcut(.cancelAction)
        Button(L("保存")) {
          save(result)
          dismiss()
        }.buttonStyle(Pill(primary: true)).disabled(!result.valid)
      }
    }.padding(24).frame(width: 460).background(Color.canvas)
  }
}
