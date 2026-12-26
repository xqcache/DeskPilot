import Foundation
import SystemConfiguration

struct NetworkRanking: Sendable {
  let download: [RankedProcess]
  let upload: [RankedProcess]
  var forwardedDown: Double = 0
  var forwardedUp: Double = 0

  static func localPorts(_ settings: [String: Any]) -> Set<UInt16> {
    var ports = Set<UInt16>()
    for kind in ["HTTP", "HTTPS", "SOCKS"] {
      guard (settings[kind + "Enable"] as? NSNumber)?.boolValue == true,
            let host = settings[kind + "Proxy"] as? String, local(host),
            let port = settings[kind + "Port"] as? Int, let number = UInt16(exactly: port),
            number > 0 else { continue }
      ports.insert(number)
    }
    return ports
  }

  private static func local(_ host: String) -> Bool {
    let name = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    if name == "localhost" || name == "::1" { return true }
    var address = in_addr()
    return inet_pton(AF_INET, name, &address) == 1 && UInt32(bigEndian: address.s_addr) >> 24 == 127
  }

  private static func proxyEndpoint(_ endpoint: Substring, ports: Set<UInt16>) -> Bool {
    guard let colon = endpoint.lastIndex(of: ":"), let port = UInt16(endpoint[endpoint.index(after: colon)...]),
      ports.contains(port) else { return false }
    return local(String(endpoint[..<colon]))
  }

  // Network extensions often have no NSRunningApplication. Identify the
  // extension by its declared role, independent of the VPN vendor or name.
  private static func packetTunnel(_ pid: Int32) -> Bool {
    var path = [CChar](repeating: 0, count: 4096)
    guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return false }
    let executable = String(cString: path)
    guard let range = executable.range(of: ".appex/Contents/MacOS/", options: .backwards) else { return false }
    let url = URL(fileURLWithPath: String(executable[..<range.lowerBound]) + ".appex/Contents/Info.plist")
    guard let info = NSDictionary(contentsOf: url), let ext = info["NSExtension"] as? [String: Any] else { return false }
    return ext["NSExtensionPointIdentifier"] as? String == "com.apple.networkextension.packet-tunnel"
  }

  private struct Traffic {
    let name: String
    var down = 0.0, up = 0.0
    var proxy = false
  }

  // The first frame is cumulative. Never add a process summary to its sockets.
  static func parse(_ output: String, seconds: Int, proxyPorts: Set<UInt16> = [],
                    isTunnel: (Int32) -> Bool = { _ in false }) -> Self? {
    guard seconds > 0 else { return nil }
    var frame = 0
    var detailed = false
    var owner: Int32?
    var traffic = [Int32: Traffic]()
    let divisor = Double(seconds) * 1000
    for line in output.split(whereSeparator: \.isNewline) {
      let row = line.last == "," ? line.dropLast() : line
      if row == ",bytes_in,bytes_out" || row == ",interface,bytes_in,bytes_out" {
        detailed = row.hasPrefix(",interface,")
        frame += 1
        owner = nil
        continue
      }
      guard frame == 2 else { continue }
      let fields = row.split(separator: ",", omittingEmptySubsequences: false)
      let end = fields.count
      let labelEnd = end - (detailed ? 3 : 2)
      guard labelEnd >= 1 else { continue }
      let label = fields[..<labelEnd].joined(separator: ",")
      let received = UInt64(fields[end - 2])
      let sent = UInt64(fields[end - 1])
      if detailed, let separator = label.range(of: "<->") {
        // Idle sockets can have two blank counters. They still belong to
        // the same process, as do subsequent rows until the next PID.
        guard let pid = owner, let received, let sent, received > 0 || sent > 0 else { continue }
        let interface = fields[labelEnd]
        if interface.hasPrefix("lo") {
          // Only the client side of a configured local proxy is application
          // traffic. Discard server replies and unrelated localhost transfers.
          if let space = label.firstIndex(of: " "), space < separator.lowerBound,
             proxyEndpoint(label[label.index(after: space)..<separator.lowerBound], ports: proxyPorts) {
            traffic[pid]?.proxy = true
            continue
          }
          guard proxyEndpoint(label[separator.upperBound...], ports: proxyPorts) else { continue }
        } else if interface.isEmpty { continue }
        traffic[pid]?.down += Double(received) / divisor
        traffic[pid]?.up += Double(sent) / divisor
      } else {
        owner = nil
        guard let received, let sent, let dot = label.lastIndex(of: "."), dot != label.startIndex,
          let pid = Int32(label[label.index(after: dot)...]), pid > 0 else { continue }
        owner = pid
        traffic[pid] = Traffic(name: String(label[..<dot]))
        if !detailed {
          traffic[pid]?.down = Double(received) / divisor
          traffic[pid]?.up = Double(sent) / divisor
        }
      }
    }
    guard frame == 2 else { return nil }
    var down = [RankedProcess](), up = [RankedProcess]()
    var forwardedDown = 0.0, forwardedUp = 0.0
    for (pid, item) in traffic where item.down > 0 || item.up > 0 {
      if item.proxy || isTunnel(pid) {
        forwardedDown += item.down
        forwardedUp += item.up
        continue
      }
      if item.down > 0 { down.append(RankedProcess(id: Int(pid), name: item.name, value: item.down)) }
      if item.up > 0 { up.append(RankedProcess(id: Int(pid), name: item.name, value: item.up)) }
    }
    func top(_ rows: [RankedProcess]) -> [RankedProcess] {
      Array(rows.sorted { $0.value == $1.value ? $0.id < $1.id : $0.value > $1.value }.prefix(10))
    }
    return Self(download: top(down), upload: top(up), forwardedDown: forwardedDown, forwardedUp: forwardedUp)
  }

  static func sample(seconds: Int) async -> Self? {
    let ports = localPorts(SCDynamicStoreCopyProxies(nil) as? [String: Any] ?? [:])
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
    // Only inspect socket endpoints in memory when a local proxy is configured.
    let mode = ports.isEmpty ? ["-P", "-t", "external", "-J", "bytes_in,bytes_out"]
                             : ["-J", "interface,bytes_in,bytes_out"]
    process.arguments = ["-n", "-x", "-d", "-L", "2", "-s", String(seconds)] + mode
    process.environment = ["LC_ALL": "C"]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard !Task.isCancelled else { return nil }
    do { try process.run() } catch { return nil }
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .utility).async {
          let data = pipe.fileHandleForReading.readDataToEndOfFile()
          process.waitUntilExit()
          let result = process.terminationStatus == 0
            ? parse(String(decoding: data, as: UTF8.self), seconds: seconds, proxyPorts: ports, isTunnel: packetTunnel) : nil
          continuation.resume(returning: result)
        }
      }
    } onCancel: {
      if process.isRunning { process.terminate() }
    }
  }
}
