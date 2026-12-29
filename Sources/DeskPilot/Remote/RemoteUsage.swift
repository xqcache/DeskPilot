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
  // All database access runs on the writer queue. Its snapshots include days
  // loaded before activation, even if a first press arrives during migration.
  private final class Writer {
    let defaults: UserDefaults
    let url: URL
    var database: StatisticsDB?
    var base = [Int: RemoteTotals]()
    var failed = false
    init(_ defaults: UserDefaults, url: URL) { self.defaults = defaults; self.url = url }
    func open() {
      let key = "remoteDailyUsage.v1"
      failed = false
      base = [:]
      do {
        if let legacy = defaults.data(forKey: key) {
          base = try JSONDecoder().decode([Int: RemoteTotals].self, from: legacy)
        }
        let db = try StatisticsDB(url: url)
        try db.prepareRemote()
        try db.storeRemote(base)
        let loaded = try db.loadRemote()
        for (day, old) in base {
          guard let saved = loaded[day], saved.samples >= old.samples, saved.sessions >= old.sessions,
            old.presses.allSatisfy({ saved.presses[$0.key, default: 0] >= $0.value })
          else { throw StatisticsDB.Failure() }
        }
        if !base.isEmpty { defaults.removeObject(forKey: key) }
        database = db
        base = loaded
      } catch { failed = true }
    }
    func save(_ sums: [Int: RemoteTotals]) {
      guard let database else { return }
      var combined = sums
      for (day, sum) in sums {
        if var total = base[day] { total.add(sum); combined[day] = total }
      }
      do { try database.storeRemote(combined) } catch { failed = true }
    }
  }

  private let queue = DispatchQueue(label: "DeskPilot.RemoteUsage", qos: .utility)
  private let writer: Writer?
  private var revision = 0
  private var saveWork: DispatchWorkItem?
  private var dirty = Set<Int>()
  private(set) var recording = false
  @Published private(set) var storageIssue = false
  @Published private var prior = [Int: RemoteTotals]()
  @Published private var days = [Int: RemoteTotals]()

  init(_ defaults: UserDefaults?, url: URL = StatisticsDB.url) {
    writer = defaults.map { Writer($0, url: url) }
  }

  func setRecording(_ on: Bool) {
    guard recording != on else { return }
    recording = on
    guard let writer else { return }
    revision += 1
    let token = revision
    if !on {
      enqueue()
      queue.async { writer.database = nil }
      return
    }
    days = [:]
    prior = [:]
    queue.async { [weak self] in
      writer.open()
      let history = writer.base, failed = writer.failed
      DispatchQueue.main.async { [weak self] in
        guard let self, self.revision == token else { return }
        self.prior = history
        self.storageIssue = failed
      }
    }
  }

  // Only used at shutdown and when synchronizing a test. Input never waits.
  func flush() {
    enqueue()
    guard let writer else { return }
    let (history, failed) = queue.sync { (writer.base, writer.failed) }
    prior = history
    storageIssue = failed
  }
  private func enqueue() {
    saveWork?.cancel()
    saveWork = nil
    guard let writer, !dirty.isEmpty else { return }
    let sums = days.filter { dirty.contains($0.key) }
    dirty.removeAll()
    queue.async { [weak self] in
      writer.save(sums)
      if writer.failed {
        DispatchQueue.main.async { [weak self] in self?.storageIssue = true }
      }
    }
  }
  private func record(_ value: RemoteTotals, on date: Date) {
    guard recording else { return }
    let day = UsagePeriod.dayID(date)
    days[day, default: RemoteTotals()].add(value)
    guard writer != nil else { return }
    dirty.insert(day)
    guard saveWork == nil else { return }
    let task = DispatchWorkItem { [weak self] in self?.enqueue() }
    saveWork = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: task)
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
    var result = RemoteTotals()
    for values in [prior, days] {
      if period == .day {
        if let day = values[range.upperBound] { result.add(day) }
      } else {
        for (key, value) in values where range.contains(key) { result.add(value) }
      }
    }
    return result
  }
}
