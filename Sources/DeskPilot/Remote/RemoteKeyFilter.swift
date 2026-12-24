import AppKit
import notify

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
  mutating func consume(
    _ code: Int64, down: Bool, repeated: Bool, now: Double, fromRemote: Bool? = nil
  ) -> Bool {
    // The Quartz key-down can arrive before the remote's HID report. When we
    // know the sender, consume the remote's native F5/I without waiting for it.
    if code == 96 || code == 34, let fromRemote {
      guard fromRemote else { return false }
      armed[code] = nil
      if down {
        blocked.insert(code)
      } else {
        blocked.remove(code)
        if voiceRepeat == code { voiceRepeat = nil }
      }
      return true
    }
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

// Reinstall only for a newly observed WeType keyboard filter ahead of ours.
// The tap list is a hint: never keep reinstalling for the same input-method tap.
struct RemoteTapOrder {
  private var repaired: UInt32?
  private var retryAfter: TimeInterval = 0

  func candidate(
    _ taps: [CGEventTapInformation], owner: pid_t, mask: CGEventMask,
    now: TimeInterval, isInputMethod: (pid_t) -> Bool
  ) -> UInt32? {
    // Avoid competing with another filter that also reinserts itself.
    guard now >= retryAfter else { return nil }
    var ahead: UInt32?
    for info in taps
    where info.enabled && info.tapPoint == .cghidEventTap
      && info.options == .defaultTap && info.processBeingTapped == 0
    {
      if info.tappingProcess == owner {
        if info.eventsOfInterest == mask { return ahead }
        continue
      }
      guard ahead == nil,
        info.eventsOfInterest & (1 << CGEventType.keyDown.rawValue) != 0,
        isInputMethod(info.tappingProcess)
      else { continue }
      guard info.eventTapID != repaired else { return nil }
      ahead = info.eventTapID
    }
    return nil
  }

  mutating func didRepair(_ id: UInt32, now: TimeInterval) {
    repaired = id
    retryAfter = now + 1
  }
}

// Some systems expose the original HID event through optional CoreGraphics SPI.
// Keep the report-based fallback for synthesized events and unsupported systems.
private enum RemoteVoiceSender {
  private typealias CopyEvent = @convention(c) (CGEvent) -> Unmanaged<CFTypeRef>?
  private typealias Sender = @convention(c) (CFTypeRef) -> UInt64
  private static let copyEvent = dlsym(
    UnsafeMutableRawPointer(bitPattern: -2), "CGEventCopyIOHIDEvent"
  ).map { unsafeBitCast($0, to: CopyEvent.self) }
  private static let sender = dlsym(
    UnsafeMutableRawPointer(bitPattern: -2), "IOHIDEventGetSenderID"
  ).map { unsafeBitCast($0, to: Sender.self) }

  static func id(of event: CGEvent) -> UInt64? {
    guard let sender, let raw = copyEvent?(event)?.takeRetainedValue() else { return nil }
    let id = sender(raw)
    return id == 0 ? nil : id
  }
}

final class RemoteKeyFilter {
  static let mask = CGEventMask(
    1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue | 1 << 14)
  private var senders = Set<UInt64>()
  private var notice: Int32?
  private var order = RemoteTapOrder()
  private var voiceHeld = false
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var edges = RemoteKeyEdges()
  var available: Bool {
    guard let tap else { return false }
    return CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap: tap)
  }
  func arm(_ codes: Set<Int64>, heldVoice: Int64?) {
    let wasHeld = voiceHeld
    voiceHeld = heldVoice != nil
    if !codes.isEmpty && !available { enable() }
    edges.arm(codes, now: ProcessInfo.processInfo.systemUptime, heldVoice: heldVoice)
    // Catch a missed notification on the next voice edge, never on repeats.
    if wasHeld != voiceHeld { restoreOrder() }
  }

  func updateSenders(_ senders: Set<UInt64>) {
    self.senders = senders
  }

  func isRemoteSender(_ id: UInt64) -> Bool { senders.contains(id) }

  func start(senders: Set<UInt64>) {
    updateSenders(senders)
    if notice == nil {
      var token: Int32 = 0
      if notify_register_dispatch(
        kCGNotifyEventTapAdded, &token, .main,
        { [weak self] value in
          guard let self, self.notice == value, !self.voiceHeld else { return }
          self.restoreOrder()
        }) == 0
      {
        notice = token
      }
    }
    enable()
  }

  private func enable() {
    if let tap, CFMachPortIsValid(tap) {
      CGEvent.tapEnable(tap: tap, enable: true)
      if available { return }
    }
    _ = install()
  }

  private func restoreOrder() {
    guard available else { return }
    var count: UInt32 = 0
    var list = Array(repeating: CGEventTapInformation(), count: 64)
    guard CGGetEventTapList(UInt32(list.count), &list, &count) == .success else { return }
    let now = ProcessInfo.processInfo.systemUptime
    let candidate = order.candidate(
      Array(list.prefix(Int(count))), owner: getpid(), mask: Self.mask, now: now
    ) {
      NSRunningApplication(processIdentifier: $0)?.bundleIdentifier
        == "com.tencent.inputmethod.wetype"
    }
    if let candidate, install() { order.didRepair(candidate, now: now) }
  }

  // Construct and enable the replacement first. Keep both the previous tap
  // and the in-flight key edges intact if creation fails.
  private func install() -> Bool {
    guard
      let t = CGEvent.tapCreate(
        tap: .cghidEventTap, place: .headInsertEventTap,
        options: .defaultTap, eventsOfInterest: Self.mask,
        callback: { _, kind, event, ptr in
          let engine = Unmanaged<RemoteKeyFilter>.fromOpaque(ptr!).takeUnretainedValue()
          if kind == .tapDisabledByTimeout || kind == .tapDisabledByUserInput {
            if let tap = engine.tap { CGEvent.tapEnable(tap: tap, enable: true) }
          } else if engine.match(event, kind: kind) {
            return nil
          }
          return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
    else { return false }
    guard let next = CFMachPortCreateRunLoopSource(nil, t, 0) else {
      CFMachPortInvalidate(t)
      return false
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), next, .commonModes)
    CGEvent.tapEnable(tap: t, enable: true)
    guard CGEvent.tapIsEnabled(tap: t) else {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), next, .commonModes)
      CFMachPortInvalidate(t)
      return false
    }
    removeTap()
    tap = t
    source = next
    return true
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
    let code = event.getIntegerValueField(.keyboardEventKeycode)
    let remote =
      (code == 96 || code == 34) ? RemoteVoiceSender.id(of: event).map(isRemoteSender) : nil
    return edges.consume(
      code, down: kind == .keyDown,
      repeated: event.getIntegerValueField(.keyboardEventAutorepeat) != 0, now: now,
      fromRemote: remote)
  }
  private func removeTap() {
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    if let tap { CFMachPortInvalidate(tap) }
    source = nil
    tap = nil
  }
  func stop() {
    if let notice { notify_cancel(notice) }
    notice = nil
    removeTap()
    senders.removeAll()
    order = RemoteTapOrder()
    voiceHeld = false
    edges = RemoteKeyEdges()
  }
  deinit { stop() }
}
