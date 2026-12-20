import AppKit

// macOS can deliver a shared HID report again as a keyboard or system event.
// Normalize both paths to virtual key codes; never treat a media ID as a keyboard code.
enum RemoteNativeKey {
  static func code(_ usage: UInt8, intercept: Bool) -> Int64? {
    guard let key = RemoteKey.usages[usage], intercept || key == .voice else { return nil }
    switch key {
    case .voice: return usage == 0x3e ? 96 : 34
    case .up: return 126
    case .down: return 125
    case .left: return 123
    case .right: return 124
    case .ok: return 36
    case .back: return 53
    case .home: return 115
    case .menu: return 110
    case .tv: return 50
    case .power: return 127
    case .louder: return 72
    case .quieter: return 73
    }
  }
  static func media(_ data: Int) -> (code: Int64, down: Bool, repeated: Bool)? {
    let code: Int64
    switch (data >> 16) & 0xffff {
    case 0: code = 72
    case 1: code = 73
    case 6: code = 127
    case 25: code = 110
    default: return nil
    }
    let state = (data >> 8) & 0xff
    guard state == 0xa || state == 0xb else { return nil }
    return (code, state == 0xa, data & 1 != 0)
  }
}

// Match a new key only at the edge of a confirmed remote report. Follow its
// repeats and release without filtering unrelated typing during dictation.
struct RemoteKeyEdges {
  private var armed: [Int64: Double] = [:]
  private var blocked = Set<Int64>()
  // The native key-down can precede the HID report. In that case only
  // suppress repeats while the same voice usage is physically held.
  private var voiceRepeat: Int64?
  mutating func arm(_ codes: Set<Int64>, now: Double, heldVoice: Int64? = nil) {
    if let old = voiceRepeat, old != heldVoice {
      armed[old] = nil
      voiceRepeat = nil
    }
    if let heldVoice, codes.contains(heldVoice) { voiceRepeat = heldVoice }
    for code in codes { armed[code] = now + 0.16 }
  }
  mutating func consume(_ code: Int64, down: Bool, repeated: Bool, now: Double) -> Bool {
    if down && repeated { return blocked.contains(code) || voiceRepeat == code }
    if voiceRepeat == code { voiceRepeat = nil }
    if !down {
      armed[code] = nil
      return blocked.remove(code) != nil
    }
    blocked.remove(code)
    guard let until = armed.removeValue(forKey: code), now <= until else { return false }
    blocked.insert(code)
    return true
  }
}

final class RemoteKeyFilter {
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var edges = RemoteKeyEdges()
  var available: Bool {
    guard let tap else { return false }
    return CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap: tap)
  }
  func arm(_ codes: Set<Int64>, heldVoice: Int64?) {
    if !codes.isEmpty && !available { start() }
    edges.arm(codes, now: ProcessInfo.processInfo.systemUptime, heldVoice: heldVoice)
  }
  func start() {
    if let tap, CFMachPortIsValid(tap) {
      CGEvent.tapEnable(tap: tap, enable: true)
      if available { return }
    }
    stop()
    let mask = CGEventMask(
      1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue | 1 << 14)
    guard
      let t = CGEvent.tapCreate(
        tap: .cghidEventTap, place: .headInsertEventTap,
        options: .defaultTap, eventsOfInterest: mask,
        callback: { _, kind, event, ptr in
          let engine = Unmanaged<RemoteKeyFilter>.fromOpaque(ptr!).takeUnretainedValue()
          if kind == .tapDisabledByTimeout || kind == .tapDisabledByUserInput {
            if let tap = engine.tap { CGEvent.tapEnable(tap: tap, enable: true) }
          } else if engine.match(event, kind: kind) {
            return nil
          }
          return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
    else {
      return
    }
    tap = t
    source = CFMachPortCreateRunLoopSource(nil, t, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: t, enable: true)
  }
  private func match(_ event: CGEvent, kind: CGEventType) -> Bool {
    let now = ProcessInfo.processInfo.systemUptime
    if kind.rawValue == 14 {
      guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8,
        let media = RemoteNativeKey.media(ns.data1)
      else { return false }
      return edges.consume(media.code, down: media.down, repeated: media.repeated, now: now)
    }
    guard kind == .keyDown || kind == .keyUp else { return false }
    return edges.consume(
      event.getIntegerValueField(.keyboardEventKeycode), down: kind == .keyDown,
      repeated: event.getIntegerValueField(.keyboardEventAutorepeat) != 0, now: now)
  }
  func stop() {
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    if let tap { CFMachPortInvalidate(tap) }
    source = nil
    tap = nil
    edges = RemoteKeyEdges()
  }
  deinit { stop() }
}
