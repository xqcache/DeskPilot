import SwiftUI

struct RemoteTotals: Codable, Equatable {
  var samples: Int64 = 0
  var sessions = 0
  var presses = [String: Int]()
  var count: Int { presses.values.reduce(0, +) }
  var duration: String {
    let s = samples / 16000
    if s >= 3600 { return L("\(s/3600) 小时 \(s/60%60) 分") }
    if s >= 60 { return L("\(s/60) 分 \(s%60) 秒") }
    if s == 0 && samples > 0 { return L("不足 1 秒") }
    return L("\(s) 秒")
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
      try db.prepareRemote()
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
  private func record(_ value: RemoteTotals, on date: Date) {
    let day = UsagePeriod.dayID(date)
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
    let range = period.days(through: now)
    if period == .day { return days[range.upperBound] ?? RemoteTotals() }
    return days.reduce(into: RemoteTotals()) { result, entry in
      if range.contains(entry.key) { result.add(entry.value) }
    }
  }
}
