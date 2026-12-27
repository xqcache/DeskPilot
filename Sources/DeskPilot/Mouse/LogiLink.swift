import AppKit
import IOKit.hid

struct LogiSettings: Equatable {
  var name: String?
  var dpi: Int?, wheel: Int?, threshold: Int?, resolution: UInt8?, thumbInvert: Bool?
  var divertible = Set<Int>()
  var message = L("正在检测…")
  var available: Bool {
    dpi != nil || wheel != nil || resolution != nil || thumbInvert != nil || !divertible.isEmpty
  }
}
/// HID++ 2.0 long reports. Query feature indices for each connection. Never change
/// persistent button routing or capture a control that another driver has diverted.
final class LogiLink {
  var changed: ((LogiSettings) -> Void)?
  var press: ((Int, Bool) -> Void)?
  private let device: IOHIDDevice, bolt: Bool
  private var address: UInt8
  private var settings = LogiSettings()
  private var features = [Int: UInt8]()
  private var diverted = Set<Int>(), held = Set<Int>(), desired = Set<Int>()
  private var busy = false, closing = false
  private var reply: (([UInt8]?) -> Void)?
  private var ticket = 0
  private var expect = [UInt8]()
  private let cids = [MouseKey.thumb: 0xc3, MouseKey.mode: 0xc4]
  init(device: IOHIDDevice, bolt: Bool) {
    self.device = device
    self.bolt = bolt
    address = bolt ? 1 : 255
  }
  static func packet(_ address: UInt8, _ feature: UInt8, _ function: UInt8, _ args: [UInt8])
    -> [UInt8]
  {
    [17, address, feature, (function << 4) | 13] + args.prefix(16)
      + Array(repeating: 0, count: max(0, 16 - args.count))
  }
  @discardableResult private func send(_ bytes: [UInt8]) -> Bool {
    bytes.withUnsafeBufferPointer {
      IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 17, $0.baseAddress!, bytes.count)
        == kIOReturnSuccess
    }
  }
  @MainActor private func query(_ feature: UInt8, _ function: UInt8, _ args: [UInt8] = []) async
    -> [UInt8]?
  {
    guard !closing, reply == nil else { return nil }
    let bytes = Self.packet(address, feature, function, args)
    return await withCheckedContinuation { continuation in
      ticket += 1
      let token = ticket
      expect = Array(bytes[1...3])
      reply = { continuation.resume(returning: $0) }
      Task { @MainActor [weak self] in
        try? await Task.sleep(nanoseconds: 350_000_000)
        if self?.ticket == token { self?.finish(nil) }
      }
      if !send(bytes) { finish(nil) }
    }
  }
  private func finish(_ data: [UInt8]?) {
    let cb = reply
    reply = nil
    cb?(data)
  }
  func receive(_ bytes: [UInt8]) {
    guard bytes.count >= 7, bytes[1] == address else { return }
    if bytes[2] == features[0x1b04], bytes[3] == 0 {
      let codes = Set(
        stride(from: 4, to: min(12, bytes.count - 1), by: 2).map {
          Int(bytes[$0]) * 256 + Int(bytes[$0 + 1])
        })
      let down = Set(diverted.filter { codes.contains(cids[$0]!) })
      for k in held.symmetricDifference(down) { press?(k, down.contains(k)) }
      held = down
    } else if Array(bytes[1...3]) == expect {
      finish(Array(bytes.dropFirst(4)))
    } else if bytes[2] == 255 && expect.count == 3 && bytes[3] == expect[1] && bytes[4] == expect[2]
    {
      finish(nil)
    }
  }
  @MainActor private func index(_ feature: Int) async -> UInt8? {
    if let i = features[feature] { return i }
    guard let i = await query(0, 0, [UInt8(feature >> 8), UInt8(feature & 255)])?.first, i > 0
    else { return nil }
    features[feature] = i
    return i
  }
  @MainActor private func probe() async -> LogiSettings {
    var s = LogiSettings()
    if bolt {
      for slot in 1...6 {
        address = UInt8(slot)
        features.removeAll()
        guard let name = await index(5), let kind = await query(name, 2)?.first, kind == 3,
          let length = await query(name, 0)?.first, length > 0, length <= 64
        else { continue }
        var buffer = [UInt8]()
        while buffer.count < Int(length), let part = await query(name, 1, [UInt8(buffer.count)]),
          !part.isEmpty
        { buffer += part }
        guard buffer.count >= length else { continue }
        s.name = String(decoding: buffer.prefix(Int(length)), as: UTF8.self).replacingOccurrences(
          of: "|", with: "")
        break
      }
      guard s.name != nil else { return s }
    }
    if let f = await index(0x2201), let a = await query(f, 2, [0]), a.count >= 3, a[0] == 0 {
      let value = Int(a[1]) * 256 + Int(a[2])
      if value > 0 { s.dpi = value }
    }
    if let f = await index(0x2110), let a = await query(f, 0), a.count >= 2, [1, 2].contains(a[0]) {
      s.wheel = Int(a[0])
      s.threshold = Int(a[1])
    }
    if let f = await index(0x2121), let value = await query(f, 1)?.first, value & 1 == 0 {
      s.resolution = value
    }
    if let f = await index(0x2150), let a = await query(f, 1), a.count >= 2, a[0] == 0 {
      s.thumbInvert = a[1] & 1 == 1
    }
    if let f = await index(0x1b04), let count = await query(f, 0)?.first, count <= 48 {
      for i in 0..<count {
        guard let a = await query(f, 1, [i]), a.count > 4, a[4] & 32 != 0,
          let key = cids.first(where: { $0.value == Int(a[0]) * 256 + Int(a[1]) })?.key,
          let flags = await query(f, 2, [a[0], a[1]]), flags.count > 2,
          flags[2] & 5 == 0 || diverted.contains(key)
        else { continue }
        s.divertible.insert(key)
      }
    }
    s.message = s.available ? L("已读取设备配置") : L("无法读取 HID++，可使用通用按键和滚轮。")
    return s
  }
  func read() {
    guard !busy, !closing else { return }
    busy = true
    Task { @MainActor in
      settings = await probe()
      busy = false
      changed?(settings)
      sync()
    }
  }
  func write(_ proposed: LogiSettings) {
    guard !busy, !closing else { return }
    busy = true
    Task { @MainActor in
      var ok = true
      if let f = features[0x2201], let d = proposed.dpi, d != settings.dpi, (200...8000).contains(d)
      {
        if await query(f, 3, [0, UInt8(d >> 8), UInt8(d & 255)]) == nil { ok = false }
      }
      if let f = features[0x2110], let m = proposed.wheel, let t = proposed.threshold,
        m != settings.wheel || t != settings.threshold
      {
        if await query(f, 1, [UInt8(m), UInt8(t), 0]) == nil { ok = false }
      }
      if let f = features[0x2121], let h = proposed.resolution, h != settings.resolution {
        if await query(f, 2, [h]) == nil { ok = false }
      }
      if let f = features[0x2150], let inv = proposed.thumbInvert, inv != settings.thumbInvert {
        if await query(f, 2, [0, inv ? 1 : 0]) == nil { ok = false }
      }
      let result = await probe()
      settings = result
      if !ok || result.dpi != proposed.dpi || result.wheel != proposed.wheel
        || result.threshold != proposed.threshold || result.resolution != proposed.resolution
        || result.thumbInvert != proposed.thumbInvert
      {
        settings.message = L("部分设置未生效，已重新读取设备。")
      }
      busy = false
      changed?(settings)
      sync()
    }
  }
  func divert(_ keys: Set<Int>) {
    desired = keys
    sync()
  }
  private func sync() {
    let target = desired.intersection(settings.divertible)
    guard !busy, !closing, target != diverted, let feature = features[0x1b04] else { return }
    busy = true
    Task { @MainActor in
      for key in diverted.symmetricDifference(target) {
        let code = cids[key]!
        let on = target.contains(key)
        let args: [UInt8] = [0, UInt8(code), on ? 3 : 2, 0, 0]
        guard let data = await query(feature, 3, args), data.starts(with: args.prefix(3)) else {
          settings.message = L("独立按键接管未确认，请检查其他鼠标驱动。")
          changed?(settings)
          continue
        }
        if on {
          diverted.insert(key)
        } else {
          diverted.remove(key)
          if held.remove(key) != nil { press?(key, false) }
        }
      }
      busy = false
      if desired.intersection(settings.divertible) != target { sync() }
    }
  }
  func close() {
    closing = true
    finish(nil)
    if let f = features[0x1b04] {
      for key in diverted { send(Self.packet(address, f, 3, [0, UInt8(cids[key]!), 2, 0, 0])) }
    }
    diverted = []
    held = []
  }
}
