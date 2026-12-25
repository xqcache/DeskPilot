import Foundation
import IOKit

struct CoreGroup: Equatable {
  let name: String
  let count: Int
  let usage: Double
}

// Resolve the cluster IDs once. Unknown topologies fall back to user/system statistics.
struct CoreGroups {
  private struct Cluster {
    let name: String
    let indices: [Int]
  }
  private static let topology: [Cluster] = {
    let root = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
    guard root != 0 else { return [] }
    defer { IOObjectRelease(root) }
    var iterator: io_iterator_t = 0
    guard IORegistryEntryGetChildIterator(root, "IODeviceTree", &iterator) == KERN_SUCCESS else { return [] }
    defer { IOObjectRelease(iterator) }
    var groups: [String: [Int]] = [:]
    while true {
      let entry = IOIteratorNext(iterator)
      guard entry != 0 else { break }
      defer { IOObjectRelease(entry) }
      func bytes(_ name: String) -> Data? {
        IORegistryEntryCreateCFProperty(entry, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data
      }
      guard let id = bytes("cpu-id"), id.count == 4, let kind = bytes("cluster-type")?.first else { continue }
      let index = Int(id.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
      groups[String(UnicodeScalar(kind)), default: []].append(index)
    }
    let keys = groups["E"] == nil ? ["P", "M"] : ["P", "E"]
    guard groups.count == 2 else { return [] }
    var result = [Cluster]()
    for (level, key) in keys.enumerated() {
      let prefix = "hw.perflevel\(level)."
      var count: Int32 = 0, length = MemoryLayout<Int32>.size
      var name = [CChar](repeating: 0, count: 64)
      guard let indices = groups[key],
        sysctlbyname(prefix + "logicalcpu", &count, &length, nil, 0) == 0,
        count == indices.count else { return [] }
      length = name.count
      guard sysctlbyname(prefix + "name", &name, &length, nil, 0) == 0,
        let label = ["Super":"超级核心", "Performance":"性能核心", "Efficiency":"能效核心"][String(cString: name)]
        else { return [] }
      result.append(Cluster(name: label, indices: indices))
    }
    return result
  }()

  private var previous: [Int32] = []
  mutating func sample() -> [CoreGroup] {
    guard !Self.topology.isEmpty else { return [] }
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    var info: processor_info_array_t?
    var count: mach_msg_type_number_t = 0
    var cores: natural_t = 0
    guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cores, &info, &count) == KERN_SUCCESS,
      let info else { return [] }
    defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(count) * MemoryLayout<Int32>.stride)) }
    let current = Array(UnsafeBufferPointer(start: info, count: Int(count)))
    defer { previous = current }
    guard current.count == previous.count, current.count == Int(cores) * 4,
      Self.topology.flatMap(\.indices).sorted() == Array(0..<Int(cores)) else { return [] }
    return Self.topology.map { cluster in
      var total = 0.0, idle = 0.0
      for index in cluster.indices {
        for state in 0..<4 {
          let offset = index * 4 + state
          let delta = Double(UInt32(bitPattern: current[offset] &- previous[offset]))
          total += delta
          if state == Int(CPU_STATE_IDLE) { idle += delta }
        }
      }
      return CoreGroup(name: cluster.name, count: cluster.indices.count,
        usage: total == 0 ? 0 : 100 * (total - idle) / total)
    }
  }
}
