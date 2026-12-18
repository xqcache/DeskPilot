import Foundation

enum Metric: String, CaseIterable, Codable, Identifiable {
  case upload, download, memory, cpu, gpu, disk, cpuTemp, gpuTemp
  var id: Self { self }
  var title: String {
    switch self {
    case .upload: return "上传速度"
    case .download: return "下载速度"
    case .memory: return "内存占用"
    case .cpu: return "CPU 占用"
    case .gpu: return "GPU 占用"
    case .disk: return "系统盘剩余空间"
    case .cpuTemp: return "CPU 温度"
    case .gpuTemp: return "GPU 温度"
    }
  }
  var thermal: Bool { self == .cpuTemp || self == .gpuTemp }
  var network: Bool { self == .upload || self == .download }
  var unit: String { thermal ? "°C" : "%" }
  var unavailable: String {
    if thermal { return "未获取到可靠的温度传感器读数。" }
    if self == .gpu { return "当前显卡驱动未提供利用率。" }
    return "暂时没有可用读数。"
  }
  static func speed(_ value: Double) -> String {
    if value < 1000 { return String(format: "%.0f KB/s", value) }
    if value < 1_000_000 { return String(format: "%.1f MB/s", value / 1000) }
    return String(format: "%.1f GB/s", value / 1_000_000)
  }
  func value(_ number: Double?, bar: Bool = false) -> String {
    guard let number, number.isFinite else { return "—" }
    if network { return Self.speed(number) }
    let n = String(Int(number.rounded()))
    return bar && !thermal ? "%" + n : n + unit
  }
  func label(_ sample: Reading?, gb: Bool) -> String {
    let n = value(sample?.value, bar: true)
    switch self {
    case .upload: return "↑ " + n
    case .download: return "↓ " + n
    case .cpu, .cpuTemp: return "CPU: " + n
    case .gpu, .gpuTemp: return "GPU: " + n
    case .memory: return "MEM: " + (gb ? sample?.capacity?.amount ?? "—" : n)
    case .disk: return "磁盘剩余: " + n
    }
  }
}
struct Capacity: Equatable {
  let bytes: Double, total: Double
  var name = ""
  var unitBytes = 1_000_000_000.0
  var percent: Double { 100 * bytes / total }
  var amount: String { String(format: "%.1f GB", bytes / unitBytes) }
  var description: String { amount + String(format: " / %.1f GB", total / unitBytes) }
}
struct Reading: Equatable {
  let value: Double
  var capacity: Capacity?
  var hottest: Double?
  static func temperature(_ data: [Double]) -> Self? {
    let values = data.filter { (10...125).contains($0) }
    guard let max = values.max() else { return nil }
    return Reading(value: values.reduce(0, +) / Double(values.count), hottest: max)
  }
}
struct BarPreferences: Codable, Equatable {
  var enabled = Set<Metric>()
  var split = false
  var gigabytes = false
  var interval = 2
  var valid: Bool { [1, 2, 5].contains(interval) }
  var groups: [[Metric]] {
    let joined = !split && enabled.isSuperset(of: [.upload, .download])
    return Metric.allCases.compactMap { key in
      guard enabled.contains(key) else { return nil }
      if joined && key.network { return key == .upload ? [.upload, .download] : nil }
      return [key]
    }
  }
}
struct History {
  struct Point {
    let time: Double
    let value: Double
  }
  var readings = [Metric: Reading]()
  var points = [Metric: [Point]]()
  var now = 0.0
  var pending = true
  mutating func accept(_ values: [Metric: Reading], enabled: Set<Metric>, at time: Double) {
    now = time
    pending = false
    readings = values.filter { enabled.contains($0.key) && $0.value.value.isFinite }
    points = points.filter { enabled.contains($0.key) }
    for metric in enabled {
      points[metric]?.removeAll { $0.time < time - 60 }
      if let reading = readings[metric] {
        points[metric, default: []].append(Point(time: time, value: reading.value))
      }
    }
  }
  func average(_ key: Metric) -> Double? {
    guard let data = points[key], !data.isEmpty else { return nil }
    return data.reduce(0) { $0 + $1.value } / Double(data.count)
  }
  func peak(_ key: Metric) -> Double? { points[key]?.map(\.value).max() }
  static let example: Self = {
    var history = History()
    for j in 0...30 {
      let i = Double(j)
      let s = sin(i * 0.53)
      let t = sin(i * 1.31)
      let a = Capacity(bytes: (16.2 + 0.65 * s) * 1e9, total: 36e9)
      let disk = Capacity(bytes: 620e9, total: 1e12, name: "Macintosh HD")
      let demo: [Metric: Reading] = [
        .upload: Reading(value: j == 30 ? 860 : max(30, 540 + s * 278 + t * 200)),
        .download: Reading(value: j == 30 ? 2400 : 2080 + s * 930 - t * 700),
        .cpu: Reading(value: j == 30 ? 10 : 13 + s * 7 + t * 4),
        .gpu: Reading(value: j == 30 ? 20 : 21 - s * 12 + t * 5),
        .memory: Reading(value: a.percent, capacity: a),
        .disk: Reading(value: disk.percent, capacity: disk),
        .cpuTemp: Reading(value: j == 30 ? 53 : 53 + s * 3 + t, hottest: 59),
        .gpuTemp: Reading(value: j == 30 ? 48 : 48 - s * 3 + t, hottest: 54),
      ]
      history.accept(demo, enabled: Set(Metric.allCases), at: i * 2)
    }
    return history
  }()
}
