import SwiftUI

enum UsagePeriod: String, CaseIterable {
  case day = "今天"
  case week = "本周"
  case year = "今年"
  case all = "累计"
}

struct RemoteTotals: Codable, Equatable {
  var samples: Int64 = 0
  var sessions = 0
  var presses = [String: Int]()
  var count: Int { presses.values.reduce(0, +) }
  var duration: String {
    let s = samples / 16000
    if s >= 3600 { return "\(s/3600) 小时 \(s/60%60) 分" }
    if s >= 60 { return "\(s/60) 分 \(s%60) 秒" }
    if s == 0 && samples > 0 { return "不足 1 秒" }
    return "\(s) 秒"
  }
  mutating func add(_ other: Self) {
    samples += other.samples
    sessions += other.sessions
    presses.merge(other.presses, uniquingKeysWith: +)
  }
}

// Store only daily totals on this Mac. No audio, transcripts, app names or event timestamps.
final class RemoteUsage: ObservableObject {
  private static let key = "remoteDailyUsage.v1"
  private let queue = DispatchQueue(label: "DeskPilot.RemoteUsage", qos: .utility)
  private var database: StatisticsDB?
  @Published private(set) var storageIssue = false
  @Published private var days = [Int: RemoteTotals]()
  init(_ defaults: UserDefaults? = .standard, url: URL = StatisticsDB.url) {
    guard let defaults else { return }
    do {
      if let legacy = defaults.data(forKey: Self.key) {
        days = try JSONDecoder().decode([Int: RemoteTotals].self, from: legacy)
      }
      let db = try StatisticsDB(url: url)
      try db.storeRemote(days)
      let loaded = try db.loadRemote()
      for (day, old) in days {
        guard let saved = loaded[day], saved.samples >= old.samples, saved.sessions >= old.sessions,
          old.presses.allSatisfy({ saved.presses[$0.key, default: 0] >= $0.value })
        else { throw StatisticsDB.Failure() }
      }
      if !days.isEmpty { defaults.removeObject(forKey: Self.key) }
      database = db
      days = loaded
    } catch { storageIssue = true }
  }
  func flush() { queue.sync {} }
  static var calendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = .current
    c.firstWeekday = 2
    return c
  }
  private static func day(_ date: Date, _ calendar: Calendar) -> Int {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return (parts.year ?? 0) * 10000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
  }
  private func record(_ value: RemoteTotals, on date: Date) {
    let day = Self.day(date, Self.calendar)
    days[day, default: RemoteTotals()].add(value)
    guard let database, let sum = days[day] else { return }
    queue.async { [weak self] in
      do { try database.storeRemote([day: sum]) } catch {
        DispatchQueue.main.async { [weak self] in self?.storageIssue = true }
      }
    }
  }
  func press(_ keys: Set<RemoteKey>, at date: Date = Date()) {
    guard !keys.isEmpty else { return }
    var value = RemoteTotals()
    for k in keys { value.presses[k.rawValue] = 1 }
    record(value, on: date)
  }
  func voice(samples: Int64, started: Date) {
    guard samples > 0 else { return }
    record(RemoteTotals(samples: samples, sessions: 1), on: started)
  }
  func totals(_ period: UsagePeriod, at now: Date) -> RemoteTotals {
    let cal = Self.calendar
    let today = Self.day(now, cal)
    let start: Int
    switch period {
    case .day: return days[today] ?? RemoteTotals()
    case .week: start = Self.day(cal.dateInterval(of: .weekOfYear, for: now)?.start ?? now, cal)
    case .year: start = (today / 10000) * 10000 + 101
    case .all: start = 0
    }
    return days.reduce(into: RemoteTotals()) { result, entry in
      if (start...today).contains(entry.key) { result.add(entry.value) }
    }
  }
}

struct RemoteUsageView: View {
  @ObservedObject var usage: RemoteUsage
  @State private var period = UsagePeriod.day
  var body: some View {
    TimelineView(.everyMinute) { context in
      let current = usage.totals(period, at: context.date)
      let peak = max(1, current.presses.values.max() ?? 0)
      VStack(alignment: .leading, spacing: 14) {
        if usage.storageIssue { Text("本机统计数据库读写失败，新记录可能无法保存。").foregroundStyle(.orange) }
        HStack {
          Label("语音使用", systemImage: "waveform").font(.sectionTitle)
          Spacer()
          Text("按实际传输的音频时长计算").foregroundStyle(Color.quiet).font(.callout)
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
                  Text(item.rawValue).fontWeight(.medium)
                  Spacer()
                  if selected { Image(systemName: "checkmark.circle.fill") }
                }.foregroundStyle(selected ? Color.accentColor : Color.quiet)
                Text(totals.duration).font(.system(size: 20, weight: .semibold)).lineLimit(1)
                  .minimumScaleFactor(0.7)
                Text("使用 \(totals.sessions) 次").foregroundStyle(Color.quiet).font(.callout)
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
          Text(period.rawValue + "按键统计").font(.sectionTitle)
          Spacer()
          Text("共 \(current.count) 次").font(.callout).foregroundStyle(Color.quiet)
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
                Text(key.rawValue).lineLimit(1).frame(width: 68, alignment: .leading)
                GeometryReader { geo in
                  Capsule().fill(Color.secondary.opacity(0.13)).overlay(alignment: .leading) {
                    Capsule().fill(color).frame(
                      width: geo.size.width * CGFloat(value) / CGFloat(peak))
                  }
                }.frame(height: 6)
                Text("\(value)").monospacedDigit().frame(minWidth: 34, alignment: .trailing)
              }.frame(height: 42)
            }
          }.padding(.vertical, 7)
        }
        Text("点选时间范围查看按键次数。本周从周一开始，长按连发只算一次。统计仅保存在本机，不保存语音和文字。")
          .font(.callout).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}
