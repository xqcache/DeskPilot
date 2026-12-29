import SwiftUI

struct RemoteUsageView: View {
  @ObservedObject var usage: RemoteUsage
  @Binding var record: Bool
  @State private var period = UsagePeriod.day
  var body: some View {
    TimelineView(.everyMinute) { context in
      let current = usage.totals(period, at: context.date)
      let peak = max(1, current.presses.values.max() ?? 0)
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 12) {
          Label(L("记录遥控器使用统计"), systemImage: "chart.bar").font(.sectionTitle)
          Spacer()
          Toggle(L("记录遥控器使用统计"), isOn: $record).toggleStyle(PilotSwitch())
        }
        if usage.storageIssue { Text(L("本机统计数据库读写失败，新记录可能无法保存。")).foregroundStyle(.orange) }
        HStack {
          Label(L("语音使用"), systemImage: "waveform").font(.sectionTitle)
          Spacer()
          Text(L("按实际传输的音频时长计算")).foregroundStyle(Color.quiet).font(.callout)
        }
        HStack(spacing: 10) {
          ForEach(UsagePeriod.allCases, id: \.self) { item in
            let totals = usage.totals(item, at: context.date)
            let selected = item == period
            Button {
              period = item
            } label: {
              VStack(alignment: .leading, spacing: 7) {
                HStack {
                  Text(item.rawValue.uiText).fontWeight(.medium)
                  Spacer()
                  if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
                }.foregroundStyle(selected ? Color.textInk : Color.quiet)
                Text(totals.duration).font(.system(size: 20, weight: .semibold)).lineLimit(1)
                  .minimumScaleFactor(0.7)
                Text(L("使用 \(totals.sessions) 次")).foregroundStyle(Color.quiet).font(.callout)
              }.monospacedDigit().padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(
                  selected ? Color.accentColor.opacity(0.09) : Color.soft,
                  in: RoundedRectangle(cornerRadius: 14)
                )
                .overlay(
                  RoundedRectangle(cornerRadius: 14).stroke(
                    selected ? Color.accentColor : Color.strokeLine))
            }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
          }
        }
        HStack {
          Text(period.rawValue.uiText + L("按键统计")).font(.sectionTitle)
          Spacer()
          Text(L("共 \(current.count) 次")).font(.callout).foregroundStyle(Color.quiet)
        }
        Box {
          LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 32), GridItem(.flexible())], spacing: 0
          ) {
            ForEach(RemoteKey.allCases, id: \.self) { key in
              let value = current.presses[key.rawValue, default: 0]
              let color: Color =
                key == .voice
                ? .indigo
                : [.louder, .quieter].contains(key) ? .teal : key == .power ? .red : .blue
              HStack(spacing: 10) {
                Badge(symbol: key.symbol, color: color, size: 24)
                Text(key.rawValue.uiText).lineLimit(1).frame(width: 95, alignment: .leading)
                GeometryReader { geo in
                  Capsule().fill(Color.secondary.opacity(0.13)).overlay(alignment: .leading) {
                    Capsule().fill(color).frame(
                      width: geo.size.width * CGFloat(value) / CGFloat(peak))
                  }
                }.frame(height: 6)
                Text("\(value)").monospacedDigit().frame(minWidth: 34, alignment: .trailing)
              }.frame(height: 38)
            }
          }.padding(.vertical, 7)
        }
        Text(L("点选时间范围查看按键次数。本周从周一开始，长按连发只算一次。统计仅保存在本机，不保存语音和文字。"))
          .font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}
