import Foundation
import IOKit
import SystemConfiguration

// Confined to the sampling queue. Counters are never shared across enabled sessions.
final class SystemSampler {
  struct Traffic {
    let sent: UInt64, received: UInt64
    func rate(since old: Self, elapsed: Double) -> (up: Double, down: Double) {
      guard elapsed > 0, sent >= old.sent, received >= old.received else { return (0, 0) }
      return (
        Double(sent - old.sent) / elapsed / 1000, Double(received - old.received) / elapsed / 1000
      )
    }
  }
  private var previousTraffic: [UInt32: Traffic]?
  private var lastTime = 0.0
  private var coreGroups = CoreGroups()
  private var previousCPU: [UInt32]?
  private var sensors: SMCReader?
  private var connectionRetry = SensorRetry()
  private let openSensors: () -> SMCReader?
  init(openSensors: @escaping () -> SMCReader? = { SMCReader() }) {
    self.openSensors = openSensors
  }
  private var physical = Set<UInt32>()
  private var scanAt = 0.0
  private func traffic(at time: Double) -> [UInt32: Traffic]? {
    if time >= scanAt {
      guard let list = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return nil }
      physical = Set(
        list.compactMap { nic -> UInt32? in
          guard let name = SCNetworkInterfaceGetBSDName(nic) as String?,
            let kind = SCNetworkInterfaceGetInterfaceType(nic) as String?,
            ["IEEE80211", "Ethernet", "WWAN"].contains(kind),
            name.hasPrefix("en") || name.hasPrefix("pdp_ip")
          else { return nil }
          return if_nametoindex(name)
        })
      scanAt = time + 10
    }
    var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
    var size = 0
    guard sysctl(&mib, 6, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var data = Data(count: size)
    let result = data.withUnsafeMutableBytes { sysctl(&mib, 6, $0.baseAddress, &size, nil, 0) }
    guard result == 0, size <= data.count else { return nil }
    var totals = [UInt32: Traffic]()
    data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
      var i = 0
      while i + 4 <= size {
        let n = Int(raw.loadUnaligned(fromByteOffset: i, as: UInt16.self))
        guard n >= 4, i + n <= size else { break }
        defer { i += n }
        guard raw[i + 3] == RTM_IFINFO2, n >= MemoryLayout<if_msghdr2>.size else { continue }
        let header = raw.loadUnaligned(fromByteOffset: i, as: if_msghdr2.self)
        let id = UInt32(header.ifm_index)
        guard physical.contains(id), header.ifm_flags & IFF_UP != 0 else { continue }
        totals[id] = Traffic(sent: header.ifm_data.ifi_obytes, received: header.ifm_data.ifi_ibytes)
      }
    }
    return totals
  }
  static func utilization(_ current: [UInt32], _ prior: [UInt32]) -> Double? {
    cpuReading(current, prior)?.value
  }
  static func cpuReading(_ current: [UInt32], _ prior: [UInt32]) -> Reading? {
    guard current.count == 4, prior.count == 4 else { return nil }
    let d = zip(current, prior).map { Double($0 &- $1) }
    let total = d.reduce(0, +)
    guard total > 0 else { return nil }
    return Reading(value: 100 * (total - d[Int(CPU_STATE_IDLE)]) / total,
                   systemPercent: 100 * d[Int(CPU_STATE_SYSTEM)] / total)
  }
  private func cpu() -> Reading? {
    var info = host_cpu_load_info()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    let status = withUnsafeMutablePointer(to: &info) { ptr in
      ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
      }
    }
    guard status == KERN_SUCCESS else { return nil }
    let a = info.cpu_ticks
    let ticks = [a.0, a.1, a.2, a.3]
    defer { previousCPU = ticks }
    return previousCPU.flatMap { Self.cpuReading(ticks, $0) }
  }
  private func memory() -> Capacity? {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / 4)
    let status = withUnsafeMutablePointer(to: &stats) { ptr in
      ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics64(host, HOST_VM_INFO64, $0, &count)
      }
    }
    guard status == KERN_SUCCESS else { return nil }
    let used =
      max(0, Double(stats.internal_page_count) - Double(stats.purgeable_count))
      + Double(stats.wire_count) + Double(stats.compressor_page_count)
    let total = Double(ProcessInfo.processInfo.physicalMemory)
    guard total > 0 else { return nil }
    return Capacity(
      bytes: min(total, used * Double(vm_kernel_page_size)), total: total, unitBytes: 1_073_741_824)
  }
  private func disk() -> Capacity? {
    let root = URL(fileURLWithPath: "/", isDirectory: true)
    guard
      let info = try? root.resourceValues(forKeys: [
        .volumeAvailableCapacityKey, .volumeTotalCapacityKey, .volumeNameKey,
      ]),
      let free = info.volumeAvailableCapacity, let total = info.volumeTotalCapacity, total > 0,
      free >= 0, free <= total
    else { return nil }
    return Capacity(bytes: Double(free), total: Double(total), name: info.volumeName ?? L("系统盘"))
  }
  private func gpu() -> Reading? {
    var iter: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iter)
        == KERN_SUCCESS
    else { return nil }
    defer { IOObjectRelease(iter) }
    var busiest: Reading?
    while true {
      let entry = IOIteratorNext(iter)
      if entry == 0 { break }
      defer { IOObjectRelease(entry) }
      guard
        let stats = IORegistryEntryCreateCFProperty(
          entry, "PerformanceStatistics" as CFString, nil, 0)?.takeRetainedValue()
          as? [String: Any],
        let number = (stats["Device Utilization %"] ?? stats["GPU Utilization %"]) as? NSNumber,
        (0...100).contains(number.doubleValue)
      else { continue }
      // Match the core count to the accelerator contributing the displayed usage.
      if let busiest, busiest.value >= number.doubleValue { continue }
      let cores = IORegistryEntryCreateCFProperty(
        entry, "gpu-core-count" as CFString, nil, 0)?.takeRetainedValue() as? NSNumber
      busiest = Reading(value: number.doubleValue, processorCores: cores.flatMap { $0.intValue > 0 ? $0.intValue : nil })
    }
    return busiest
  }
  func sample(_ enabled: Set<Metric>, at time: Double) -> [Metric: Reading] {
    var readings = [Metric: Reading]()
    if enabled.contains(.cpu) {
      readings[.cpu] = cpu()
      let groups = coreGroups.sample()
      readings[.cpu]?.coreGroups = groups
    } else {
      coreGroups = CoreGroups()
      previousCPU = nil
    }
    if enabled.contains(.gpu) { readings[.gpu] = gpu() }
    if enabled.contains(.disk), let capacity = disk() {
      readings[.disk] = Reading(value: capacity.percent, capacity: capacity)
    }
    if enabled.contains(.memory), let capacity = memory() {
      readings[.memory] = Reading(value: capacity.percent, capacity: capacity)
    }
    if enabled.contains(where: \.network), let totals = traffic(at: time) {
      if let previousTraffic {
        var up = 0.0
        var down = 0.0
        for (id, now) in totals {
          guard let old = previousTraffic[id] else { continue }
          let rate = now.rate(since: old, elapsed: time - lastTime)
          up += rate.up
          down += rate.down
        }
        if enabled.contains(.upload) { readings[.upload] = Reading(value: up) }
        if enabled.contains(.download) { readings[.download] = Reading(value: down) }
      }
      previousTraffic = totals
      lastTime = time
    } else {
      previousTraffic = nil
    }
    if enabled.contains(where: \.thermal) || enabled.contains(.power) {
      if sensors == nil, time >= connectionRetry.next {
        sensors = openSensors()
        if sensors == nil { connectionRetry.failed(at: time) }
      }
      if enabled.contains(.power), let watts = sensors?.watts(at: time) {
        readings[.power] = Reading(value: watts)
      }
      for metric in enabled where metric.thermal {
        readings[metric] = Reading.temperature(sensors?.temperatures(gpu: metric == .gpuTemp, at: time) ?? [])
      }
      if sensors?.disconnected == true {
        sensors = nil
        connectionRetry.failed(at: time)
      } else if sensors != nil {
        connectionRetry = SensorRetry()
      }
    } else {
      sensors = nil
      connectionRetry = SensorRetry()
    }
    return readings
  }
}
