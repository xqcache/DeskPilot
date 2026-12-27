import Foundation

enum Metric: String, CaseIterable, Codable, Identifiable {
  case upload, download, memory, cpu, gpu, disk, cpuTemp, gpuTemp, power, cost
  var id: Self { self }
  var title: String {
    switch self {
    case .upload: return L("上传速度")
    case .download: return L("下载速度")
    case .memory: return L("内存占用")
    case .cpu: return L("CPU 占用")
    case .gpu: return L("GPU 占用")
    case .disk: return L("系统盘剩余空间")
    case .cpuTemp: return L("CPU 温度")
    case .gpuTemp: return L("GPU 温度")
    case .power: return L("系统总功率")
    case .cost: return L("实时电费")
    }
  }
  var processorTemperature: Metric? {
    switch self {
    case .cpu: return .cpuTemp
    case .gpu: return .gpuTemp
    default: return nil
    }
  }
  var thermal: Bool { self == .cpuTemp || self == .gpuTemp }
  var network: Bool { self == .upload || self == .download }
  var unit: String { thermal ? "°C" : self == .power ? "W" : self == .cost ? L("元/时") : "%" }
  var unavailable: String {
    if thermal { return L("未获取到可靠的温度传感器读数。") }
    if self == .power || self == .cost { return L("暂时无法读取整机功率。") }
    if self == .gpu { return L("当前显卡驱动未提供利用率。") }
    return L("暂时没有可用读数。")
  }
  static func speed(_ value: Double?, short: Bool = false) -> String {
    guard let value, value.isFinite else { return "—" }
    if value > 0 && value < 1 { return String(format: "%.0f B/s", value * 1000) }
    if value < 1000 { return String(format: "%.0f KB/s", value) }
    let mb = value < 1_000_000
    let rate = value / (mb ? 1000 : 1_000_000)
    // Keep the stacked readout within four characters without shrinking its font.
    return String(format: short && rate >= 99.95 ? "%.0f" : "%.1f", rate) + (mb ? " MB/s" : " GB/s")
  }
  func value(_ number: Double?, bar: Bool = false) -> String {
    guard let number, number.isFinite else { return "—" }
    if network { return Self.speed(number) }
    if self == .power { return String(format: "%.1f W", number) }
    if self == .cost { return String(format: "¥%.3f/h", number) }
    let n = String(Int(number.rounded()))
    return bar && !thermal ? "%" + n : n + unit
  }
  // Draw network arrows as text to align both lines at the same left edge.
  // Temperature uses the processor symbol and °C to distinguish CPU and GPU.
  var barSymbol: String? {
    switch self {
    case .cpu, .cpuTemp: return Metric.cpu.symbol
    case .gpu, .gpuTemp: return Metric.gpu.symbol
    case .disk, .memory, .power, .cost: return symbol
    case .upload, .download: return nil
    }
  }
  func iconValue(_ sample: Reading?, gb: Bool) -> String {
    if network { return (self == .upload ? "↑ " : "↓ ") + value(sample?.value) }
    if self == .power { return label(sample, gb: gb) }
    if self == .cost { return String(label(sample, gb: gb).dropFirst()) }
    if self == .memory && gb { return sample?.capacity?.amount ?? "— GB" }
    if sample == nil { return thermal ? "—°C" : "—%" }
    return value(sample?.value)
  }
  func labelParts(_ sample: Reading?, gb: Bool) -> (prefix: String, value: String) {
    let n = value(sample?.value, bar: true)
    switch self {
    case .power: return ("", n == "—" ? "— W" : n)
    case .cost: return ("", n == "—" ? "¥—/h" : n)
    case .upload: return (L("上传 "), n)
    case .download: return (L("下载 "), n)
    case .cpu, .cpuTemp: return ("CPU: ", n)
    case .gpu, .gpuTemp: return ("GPU: ", n)
    case .memory: return ("MEM: ", gb ? sample?.capacity?.amount ?? "—" : n)
    case .disk: return (L("磁盘剩余: "), n)
    }
  }
  func label(_ sample: Reading?, gb: Bool) -> String {
    let parts = labelParts(sample, gb: gb)
    return parts.prefix + parts.value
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
  var systemPercent: Double?
  var coreGroups: [CoreGroup] = []
  var processorCores: Int?
  static func temperature(_ data: [Double]) -> Self? {
    let values = data.filter { (10...125).contains($0) }
    guard let max = values.max() else { return nil }
    return Reading(value: values.reduce(0, +) / Double(values.count), hottest: max)
  }
}
enum MetricWidth: String, CaseIterable, Codable {
  case compact, comfortable, spacious
  var title: String {
    switch self {
    case .compact: return L("紧凑")
    case .comfortable: return L("舒适")
    case .spacious: return L("宽松")
    }
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    let value = try container.decode(String.self)
    // The former automatic mode is now called compact.
    guard let mode = Self(rawValue: value == "automatic" ? "compact" : value) else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown menu width")
    }
    self = mode
  }
}

enum BarStyle: String, Codable, CaseIterable {
  case gauges, symbols, text
  var title: String {
    switch self {
    case .gauges: return L("彩色仪表")
    case .symbols: return L("单色图标")
    case .text: return L("文字")
    }
  }
}

struct BarPreferences: Codable, Equatable {
  var enabled = Set<Metric>()
  var diskDevices: [DriveDevice]?
  var batteryDevices: [BatteryDevice]?
  var batteryMenuIDs: Set<String>?
  var split = false
  var gigabytes = false
  var interval = 2
  // Old archives use one flag for the six hardware labels. Preserve that
  // choice for unedited rows, including metrics that are currently hidden.
  private(set) var iconLabels: Bool? = nil
  private(set) var labelOverrides: [String: Bool]? = nil
  // Legacy per-item widths are deliberately ignored. Missing values use
  // a stable default, including archives created before the global picker.
  private(set) var widthMode: MetricWidth? = nil
  // A missing style keeps legacy archives and their per-row overrides intact.
  var style: BarStyle? = .gauges
  var presentation: BarStyle {
    get { style ?? .symbols }
    set { style = newValue }
  }
  var width: MetricWidth {
    get { widthMode ?? .comfortable }
    set { widthMode = newValue == .comfortable ? nil : newValue }
  }
  func usesIcon(_ key: Metric) -> Bool {
    if presentation == .text { return false }
    if let explicit = labelOverrides?[key.rawValue] { return explicit }
    if key.network || key == .power || key == .cost { return true }
    return iconLabels ?? true
  }
  mutating func setIcon(_ icon: Bool, for key: Metric) {
    if labelOverrides == nil { labelOverrides = [:] }
    labelOverrides?[key.rawValue] = icon
  }
  mutating func resetDisplay() {
    style = .gauges
    iconLabels = nil
    labelOverrides = nil
    width = .comfortable
    for index in devices.indices { devices[index].text = false }
  }
  static func groupKey(_ group: [Metric]) -> String {
    group.map(\.rawValue).joined(separator: "-")
  }
  func displayGroup(for key: Metric) -> [Metric] {
    if key.network && !split && enabled.contains(.upload) == enabled.contains(.download) {
      return [.upload, .download]
    }
    return [key]
  }
  var tariff: EnergyTariff?
  var recordEnergy: Bool?
  var recording: Bool { recordEnergy == true }
  var pricing: EnergyTariff { tariff ?? EnergyTariff() }
  var sampled: Set<Metric> {
    var result = enabled
    if recording { result.formUnion([.power, .cost]) }
    if result.contains(.cost) { result.insert(.power) }
    return result
  }
  var valid: Bool {
    [1, 2, 5].contains(interval) && (tariff?.valid ?? true)
      && Set(drives.map(\.id)).count == drives.count
      && drives.allSatisfy { !$0.id.isEmpty && !$0.name.isEmpty }
      && Set(devices.map(\.id)).count == devices.count
      && devices.allSatisfy { !$0.id.isEmpty && !$0.name.isEmpty }
  }
  var groups: [[Metric]] {
    Metric.allCases.compactMap { key in
      guard enabled.contains(key) else { return nil }
      let group = displayGroup(for: key)
      return group.first == key ? group : nil
    }
  }
}
struct History {
  struct Point {
    let time: Double
    let value: Double
    // Keep each sensor maximum in the same rolling window as its mean.
    let hottest: Double?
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
        points[metric, default: []].append(Point(time: time, value: reading.value, hottest: reading.hottest))
      }
    }
  }
  func average(_ key: Metric) -> Double? {
    guard let data = points[key], !data.isEmpty else { return nil }
    return data.reduce(0) { $0 + $1.value } / Double(data.count)
  }
  func peak(_ key: Metric) -> Double? { points[key]?.map(\.value).max() }
  func hottest(_ key: Metric) -> Double? { points[key]?.compactMap(\.hottest).max() }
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
        .cpu: Reading(value: j == 30 ? 33 : 23 + s * 12 + t * 6, systemPercent: 9, coreGroups: [CoreGroup(name: "性能核心", count: 12, usage: 32), CoreGroup(name: "能效核心", count: 4, usage: 34)], processorCores: 16),
        .gpu: Reading(value: j == 30 ? 20 : 21 - s * 12 + t * 5, processorCores: 40),
        .memory: Reading(value: a.percent, capacity: a),
        .disk: Reading(value: disk.percent, capacity: disk),
        .power: Reading(value: 31 + 9 * s),
        .cost: Reading(value: (31 + 9 * s) * 0.0006),
        .cpuTemp: Reading(value: j == 30 ? 53 : 53 + s * 3 + t, hottest: 59),
        .gpuTemp: Reading(value: j == 30 ? 48 : 48 - s * 3 + t, hottest: 54),
      ]
      history.accept(demo, enabled: Set(Metric.allCases), at: i * 2)
    }
    return history
  }()
}
