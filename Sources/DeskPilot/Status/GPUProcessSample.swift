import Foundation
import IOKit

// Driver counters belong to a registry client. A process can own several
// clients, and closing one must not subtract time from its surviving clients.
struct GPUProcessSample: Sendable {
  struct Client: Hashable, Sendable {
    let entry: UInt64
    let pid: Int
    let name: String

    init?(entry: UInt64, creator: String) {
      let fields = creator.split(separator: ",", maxSplits: 1)
      guard fields.count == 2, fields[0].hasPrefix("pid "),
            let pid = Int32(fields[0].dropFirst(4)), pid > 0 else { return nil }
      let name = fields[1].trimmingCharacters(in: .whitespacesAndNewlines)
      guard !name.isEmpty else { return nil }
      self.entry = entry
      self.pid = Int(pid)
      self.name = (name as NSString).lastPathComponent
    }
  }

  let uptime: TimeInterval
  let nanoseconds: [Client: UInt64]

  // nil indicates missing accounting support. An empty ranking means the
  // driver reported counters, but no observed client had positive activity.
  func ranking(since prior: Self) -> [RankedProcess]? {
    let seconds = uptime - prior.uptime
    guard seconds > 0, seconds.isFinite, !nanoseconds.isEmpty, !prior.nanoseconds.isEmpty else {
      return nil
    }
    var totals: [Int: RankedProcess] = [:]
    for (client, current) in nanoseconds {
      guard let before = prior.nanoseconds[client], current > before else { continue }
      let percent = Double(current - before) / 1_000_000_000 / seconds * 100
      let total = (totals[client.pid]?.value ?? 0) + percent
      totals[client.pid] = RankedProcess(id: client.pid, name: client.name, value: total)
    }
    return Array(totals.values.sorted {
      $0.value == $1.value ? $0.id < $1.id : $0.value > $1.value
    }.prefix(10))
  }

  static func accumulated(_ usage: [[String: Any]]) -> UInt64? {
    var total: UInt64?
    for row in usage {
      guard let time = row["accumulatedGPUTime"] as? UInt64 else { continue }
      let sum = (total ?? 0).addingReportingOverflow(time)
      guard !sum.overflow else { return nil }
      total = sum.partialValue
    }
    return total
  }

  static func read() -> Self {
    var counters: [Client: UInt64] = [:]
    var devices: io_iterator_t = 0
    if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &devices) == KERN_SUCCESS {
      defer { IOObjectRelease(devices) }
      while case let device = IOIteratorNext(devices), device != 0 {
        defer { IOObjectRelease(device) }
        var children: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(device, kIOServicePlane, &children) == KERN_SUCCESS else { continue }
        defer { IOObjectRelease(children) }
        while case let child = IOIteratorNext(children), child != 0 {
          defer { IOObjectRelease(child) }
          func property(_ key: String) -> AnyObject? {
            IORegistryEntryCreateCFProperty(child, key as CFString, nil, 0)?.takeRetainedValue()
          }
          // Prefer the per-queue breakdown. Never count the same time again
          // if the driver also provides a top-level cumulative counter.
          let usage = property("AppUsage") as? [[String: Any]]
          var entry: UInt64 = 0
          guard let time = usage.flatMap(accumulated) ?? (property("accumulatedGPUTime") as? UInt64),
                IORegistryEntryGetRegistryEntryID(child, &entry) == KERN_SUCCESS,
                let creator = property("IOUserClientCreator") as? String,
                let client = Client(entry: entry, creator: creator) else { continue }
          counters[client] = time
        }
      }
    }
    return Self(uptime: ProcessInfo.processInfo.systemUptime, nanoseconds: counters)
  }
}
