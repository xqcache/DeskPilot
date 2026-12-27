import AppKit
import CryptoKit
import DiskArbitration

struct DriveDevice: Codable, Equatable, Identifiable {
  let id: String
  let name: String
  let external: Bool
  var visible = true
  var inBar = false
  var symbol: String { external ? "externaldrive" : "internaldrive" }
}

extension BarPreferences {
  var drives: [DriveDevice] {
    get { diskDevices ?? [] }
    set { diskDevices = newValue.isEmpty ? nil : newValue }
  }
  var barDrives: [DriveDevice] { drives.filter { $0.visible && $0.inBar } }
}

struct DriveReport: Identifiable, Equatable {
  let device: DriveDevice
  let size: Int64
  var temperature: Int?
  var healthy: Bool?
  var free: Int64?
  var capacity: Int64?
  var id: String { device.id }
  var degrees: String { temperature.map { "\($0)°C" } ?? "—" }
  var usedPercent: Double? {
    guard let free, let capacity, capacity > 0, (0...capacity).contains(free) else { return nil }
    return 100 * Double(capacity - free) / Double(capacity)
  }
  static func space(_ bytes: Int64) -> String {
    bytes >= 1_000_000_000_000 ? String(format: "%.2f TB", Double(bytes) / 1e12)
      : String(format: "%.1f GB", Double(bytes) / 1e9)
  }
}

enum DriveProbe {
  typealias Row = [String: Any]
  static var smartctl: String? {
    ["/opt/homebrew/bin/smartctl", "/usr/local/bin/smartctl", "/opt/local/bin/smartctl",
     "/opt/homebrew/sbin/smartctl", "/usr/local/sbin/smartctl"].first {
      FileManager.default.isExecutableFile(atPath: $0)
    }
  }

  // Use fixed executables and diskutil's physical BSD identifiers only. Never
  // execute a path supplied by settings or request elevation.
  private static func run(_ path: String, _ args: [String]) -> Data? {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice
    do { try process.run() } catch { return nil }
    let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5, execute: timeout)
    defer { timeout.cancel() }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return data.isEmpty ? nil : data
  }

  private static func plist(_ args: String...) -> Row? {
    guard let data = run("/usr/sbin/diskutil", args) else { return nil }
    return try? PropertyListSerialization.propertyList(from: data, format: nil) as? Row
  }

  // BSD numbers can change on reconnect. Use a partition identifier, never a
  // user's volume name or a drive serial. Skip disks without an unambiguous identity.
  static func identity(_ parts: [Row]) -> String? {
    let tokens = parts.compactMap { ($0["DiskUUID"] ?? $0["VolumeUUID"]) as? String }
    guard let token = tokens.first(where: { !$0.isEmpty }) else { return nil }
    return SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  static func applySMART(_ json: Row, to report: inout DriveReport) {
    if let degrees = (json["temperature"] as? Row)?["current"] as? Int,
       (-40...150).contains(degrees) { report.temperature = degrees }
    if let passed = (json["smart_status"] as? Row)?["passed"] as? Bool { report.healthy = passed }
    if let flags = (json["nvme_smart_health_information_log"] as? Row)?["critical_warning"] as? Int,
       flags != 0 { report.healthy = false }
  }

  // Count a single-disk APFS container once, regardless of mounted volumes.
  // Do not attribute the entire capacity of a multi-disk pool to each member.
  static func space(_ parts: [Row], containers: [Row], info: (String) -> Row?) -> (Int64, Int64)? {
    var free: Int64 = 0, total: Int64 = 0
    for part in parts {
      guard let id = part["DeviceIdentifier"] as? String else { continue }
      let type = part["Content"] as? String ?? ""
      if ["Apple_APFS_ISC", "Apple_APFS_Recovery", "Apple_Boot", "EFI"].contains(type) { continue }
      let size: Int64, available: Int64
      if type == "Apple_APFS" {
        guard let container = containers.first(where: {
          guard let stores = $0["PhysicalStores"] as? [Row], stores.count == 1 else { return false }
          return stores[0]["DeviceIdentifier"] as? String == id
        }), let bytes = container["CapacityCeiling"] as? Int64,
          let remaining = container["CapacityFree"] as? Int64 else { return nil }
        size = bytes
        available = remaining
      } else {
        guard let volume = info(id),
          let bytes = volume["VolumeSize"] as? Int64, bytes > 0,
          let remaining = volume["FreeSpace"] as? Int64 else { continue }
        size = bytes
        available = remaining
      }
      guard size > 0, (0...size).contains(available) else { return nil }
      total += size
      free += available
    }
    return total > 0 ? (free, total) : nil
  }

  // Cached mount statistics avoid probing the files on removable volumes.
  private static func mountedSpace() -> [String: Row] {
    var buffer: UnsafeMutablePointer<statfs>?
    let count = getmntinfo_r_np(&buffer, MNT_NOWAIT)
    guard count > 0, let buffer else { return [:] }
    defer { free(buffer) }
    var values = [String: Row]()
    for var entry in UnsafeBufferPointer(start: buffer, count: Int(count)) {
      let source = withUnsafeBytes(of: &entry.f_mntfromname) {
        String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
      }
      guard source.hasPrefix("/dev/disk"), entry.f_bsize > 0,
        entry.f_blocks <= UInt64(Int64.max) / UInt64(entry.f_bsize),
        entry.f_bavail <= entry.f_blocks else { continue }
      values[String(source.dropFirst(5))] = [
        "VolumeSize": Int64(entry.f_blocks) * Int64(entry.f_bsize),
        "FreeSpace": Int64(entry.f_bavail) * Int64(entry.f_bsize)]
    }
    return values
  }

  static func scan(selected: Set<String>, browsing: Bool) -> [DriveReport]? {
    guard let session = DASessionCreate(nil),
      let rows = plist("list", "-plist", "physical")?["AllDisksAndPartitions"] as? [Row]
    else { return nil }
    let mounted = selected.isEmpty ? [:] : mountedSpace()
    var containers: [Row]?
    var reports = [DriveReport]()
    for row in rows {
      guard let bsd = row["DeviceIdentifier"] as? String,
        bsd.range(of: #"^disk[0-9]+$"#, options: .regularExpression) != nil else { continue }
      let slices = row["Partitions"] as? [Row] ?? []
      let parts = slices.isEmpty ? [row] : slices
      guard let id = identity(parts), browsing || selected.contains(id),
        let size = row["Size"] as? Int64, size > 0 else { continue }
      let meta = DADiskCreateFromBSDName(nil, session, bsd).flatMap { DADiskCopyDescription($0) as? Row }
      let name = (meta?[kDADiskDescriptionDeviceModelKey as String] as? String)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let internalDisk = meta?[kDADiskDescriptionDeviceInternalKey as String] as? Bool
        ?? row["OSInternal"] as? Bool ?? false
      let device = DriveDevice(id: id, name: name.flatMap { $0.isEmpty ? nil : $0 } ?? L("硬盘"),
        external: !internalDisk)
      var report = DriveReport(device: device, size: size)
      if selected.contains(id) {
        if let path = smartctl,
          let data = run(path, ["-n", "standby", "-j", "-H", "-A", "/dev/" + bsd]),
          let json = try? JSONSerialization.jsonObject(with: data) as? Row {
          applySMART(json, to: &report)
        }
        if containers == nil && parts.contains(where: { $0["Content"] as? String == "Apple_APFS" }) {
          containers = plist("apfs", "list", "-plist")?["Containers"] as? [Row] ?? []
        }
        if let (free, total) = space(parts, containers: containers ?? [], info: { mounted[$0] }) {
          report.free = free
          report.capacity = total
        }
      }
      reports.append(report)
    }
    let counts = Dictionary(grouping: reports, by: \.id)
    return reports.filter { counts[$0.id]?.count == 1 }
  }
}

final class DriveMonitor: NSObject, ObservableObject {
  @Published private(set) var reports = [DriveReport]()
  @Published private(set) var devices = [DriveDevice]()
  @Published private(set) var loading = false
  @Published private(set) var failed = false
  var changed: (() -> Void)?
  private var browsing = false
  private var sleeping = false
  private var selected: Set<String> { Set(devices.filter(\.visible).map(\.id)) }
  private var active: Bool { browsing || !selected.isEmpty }
  private let queue = DispatchQueue(label: "DeskPilot.Drives", qos: .utility)
  private var timer: Timer?
  private var revision = 0
  private var pending = false
  private var center: NotificationCenter { NSWorkspace.shared.notificationCenter }
  func report(_ id: String) -> DriveReport? { reports.first { $0.id == id } }
  var hottest: DriveReport? {
    reports.filter { selected.contains($0.id) && $0.temperature != nil }
      .max { ($0.temperature ?? 0) < ($1.temperature ?? 0) }
  }

  // Seed the offline gallery without starting a timer or probing real disks.
  func example(_ samples: [DriveReport]) {
    devices = samples.map(\.device)
    reports = samples
  }

  func select(_ devices: [DriveDevice]) {
    let previous = selected
    self.devices = devices
    if previous != selected { schedule() }
  }
  func browse(_ enabled: Bool) {
    guard browsing != enabled else { return }
    browsing = enabled
    schedule()
  }
  func pause(_ value: Bool) {
    sleeping = value
    schedule()
  }
  deinit { timer?.invalidate() }
  private func schedule() {
    revision += 1
    timer?.invalidate()
    timer = nil
    center.removeObserver(self)
    pending = false
    guard active && !sleeping else { reports = []; return }
    for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
      center.addObserver(self, selector: #selector(volumesChanged), name: name, object: nil)
    }
    let tick = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.refresh() }
    tick.tolerance = 2
    timer = tick
    RunLoop.main.add(tick, forMode: .common)
    refresh()
  }
  @objc private func volumesChanged() {
    revision += 1
    refresh()
  }
  func refresh() {
    guard active && !sleeping else { return }
    if loading { pending = true; return }
    loading = true
    let version = revision, ids = selected, list = browsing
    queue.async { [weak self] in
      let result = DriveProbe.scan(selected: ids, browsing: list)
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.loading = false
        if version == self.revision {
          self.failed = result == nil
          self.reports = result ?? []
          self.changed?()
        }
        if self.pending {
          self.pending = false
          self.refresh()
        }
      }
    }
  }
}
