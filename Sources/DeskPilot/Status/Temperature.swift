import Foundation
import IOKit

// Retry discovery failures without rescanning thousands of SMC keys every tick.
struct SensorRetry {
  private(set) var next = 0.0
  private var delay = 5.0
  mutating func failed(at time: Double) {
    next = time + delay
    delay = min(delay * 2, 300)
  }
}

// AppleSMC user client. Only query key metadata, enumerate indices and read values.
// The 80-byte wire layout is independent of Swift struct padding on both architectures.
final class SMCReader {
  private var port: io_connect_t = 0
  private struct Sensor {
    let key: UInt32
    let gpu: Bool
    let floating: Bool
  }
  private var sensors = [Sensor]()
  private(set) var disconnected = false
  enum Command: UInt8 {
    case read = 5
    case index = 8
    case info = 9
  }
  typealias Transport = (Command, UInt32, UInt32, UInt32) -> [UInt32]?
  private let transport: Transport?
  init(transport: @escaping Transport) { self.transport = transport }
  private func fetch(_ op: Command, key: UInt32 = 0, index: UInt32 = 0, length: UInt32 = 0)
    -> [UInt32]?
  {
    if let transport { return transport(op, key, index, length) }
    guard !disconnected else { return nil }
    var input = [UInt32](repeating: 0, count: 20)
    input[0] = key
    input[7] = length
    input[10] = UInt32(op.rawValue) << 16
    input[11] = index
    var output = [UInt32](repeating: 0, count: 20)
    var size = 80
    let result = input.withUnsafeBytes { src in
      output.withUnsafeMutableBytes { dst in
        IOConnectCallStructMethod(port, 2, src.baseAddress, src.count, dst.baseAddress, &size)
      }
    }
    if result == kIOReturnNotOpen || result == kIOReturnOffline || result == kIOReturnNoDevice
        || result == MACH_SEND_INVALID_DEST { disconnected = true }
    guard result == KERN_SUCCESS, size == 80, output[10] & 0xff == 0 else { return nil }
    return output
  }

  init?() {
    transport = nil
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }
    guard IOServiceOpen(service, mach_task_self_, 0, &port) == KERN_SUCCESS else { return nil }
  }

  // PSTR is the system total in watts. Reject absent/zero keys instead of
  // adding component estimates or counting missing samples as free energy.
  private var hasPower: Bool?
  private var powerRetry = SensorRetry()
  func watts(at time: Double = ProcessInfo.processInfo.systemUptime) -> Double? {
    if hasPower == nil, time >= powerRetry.next {
      guard let info = fetch(.info, key: 0x5053_5452) else {
        powerRetry.failed(at: time)
        return nil
      }
      hasPower = info[8] == 0x666c_7420 && info[7] == 4
    }
    guard hasPower == true, let value = fetch(.read, key: 0x5053_5452, length: 4)?[12] else { return nil }
    let watts = Double(Float(bitPattern: value))
    return watts.isFinite && watts > 0 && watts < 5000 ? watts : nil
  }
  private var scanned = false
  private var scanRetry = SensorRetry()
  private func scanTemperatures(at time: Double) {
    guard !scanned, time >= scanRetry.next else { return }
    guard let count = fetch(.read, key: 0x234b_4559, length: 4)?[12].bigEndian, count > 0,
      count < 16000
    else { scanRetry.failed(at: time); return }
    var partial = false
    var discovered = [Sensor]()
    for index in 0..<count {
      guard !disconnected else { return }
      guard let key = fetch(.index, index: index)?[0] else { partial = true; continue }
      let name = String(decoding: withUnsafeBytes(of: key.bigEndian) { Array($0) }, as: UTF8.self)
      #if arch(arm64)
        let gpu = name.hasPrefix("Tg")
        guard gpu || name.hasPrefix("Tp") || name.hasPrefix("Te") else { continue }
      #else
        let gpu = ["TG0D", "TG0P", "TG1D"].contains(name)
        guard gpu || ["TC0D", "TC0P", "TC0E", "TC0F"].contains(name) else { continue }
      #endif
      guard let info = fetch(.info, key: key) else { partial = true; continue }
      let floating = info[8] == 0x666c_7420 && info[7] == 4
      guard floating || (info[8] == 0x7370_3738 && info[7] == 2) else { continue }
      discovered.append(Sensor(key: key, gpu: gpu, floating: floating))
    }
    if partial {
      scanRetry.failed(at: time)
      let found = Set(discovered.map(\.key))
      discovered += sensors.filter { !found.contains($0.key) }
    } else {
      scanned = true
    }
    sensors = discovered
  }
  func temperatures(gpu: Bool, at time: Double = ProcessInfo.processInfo.systemUptime) -> [Double] {
    scanTemperatures(at: time)
    return sensors.compactMap { sensor in
      guard sensor.gpu == gpu,
        let word = fetch(.read, key: sensor.key, length: sensor.floating ? 4 : 2)?[12]
      else { return nil }
      let degrees =
        sensor.floating
        ? Double(Float(bitPattern: word))
        : Double(Int16(bitPattern: UInt16(truncatingIfNeeded: word).bigEndian)) / 256
      return (10...125).contains(degrees) ? degrees : nil
    }
  }
  deinit { if port != 0 { IOServiceClose(port) } }
}
