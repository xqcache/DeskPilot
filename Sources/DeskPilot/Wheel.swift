import AppKit

enum ZoomMode: String, CaseIterable, Codable {
  case off = "停用"
  case keys = "⌘ + / −"
  case pinch = "模拟捏合手势"
}
enum Trigger: String, CaseIterable, Codable {
  case ctrl = "⌃ Control"
  case option = "⌥ Option"
  case shift = "⇧ Shift"
  case cmd = "⌘ Command"
  case both = "⌃⌥ Control + Option"
  case middle = "鼠标中键"
  case back = "侧键 3"
  case forward = "侧键 4"
  func matches(_ flags: CGEventFlags) -> Bool {
    switch self {
    case .ctrl: return flags.contains(.maskControl)
    case .option: return flags.contains(.maskAlternate)
    case .cmd: return flags.contains(.maskCommand)
    case .shift: return flags.contains(.maskShift)
    case .both: return flags.contains([.maskControl, .maskAlternate])
    default:
      return CGEventSource.buttonState(
        .combinedSessionState,
        button: CGMouseButton(rawValue: self == .middle ? 2 : self == .back ? 3 : 4)!)
    }
  }
}
enum SideAction: String, CaseIterable, Codable {
  case back = "后退"
  case forward = "前进"
  case smooth = "切换平滑滚动"
  case pin = "置顶当前窗口"
  case pass = "无操作"
}
struct Preferences: Codable, Equatable {
  var bar: BarPreferences?
  var remote: RemotePreferences?
  var mouse = false, zoom = false, keys = true, pin = false, display = true
  var smooth = true, reverse = false, horizontal = false, vertical = true
  var speed = 52.0, duration = 190.0
  var side = false, media = false, panelVolume = true
  var back = SideAction.back, forward = SideAction.forward
  var accelerate: Trigger? = .option
  var swap: Trigger? = .shift
  var bypass: Trigger?
  var dead = 0.0, rate = 1.0
  var exceptions = Set<String>()
  var trigger = Trigger.ctrl, zoomMode = ZoomMode.pinch
  var power = 1.0, invertZoom = false, continuous = false, inertia = false
  var modes: [String: ZoomMode] = [
    "com.google.Chrome": .off, "com.apple.finder": .keys, "com.apple.Terminal": .keys,
    "com.microsoft.VSCode": .keys, "com.apple.dt.Xcode": .keys, "org.kicad.kicad": .keys,
    "org.qt-project.assistant": .keys,
  ]
  var opacity = 0.96, clickThrough = false
  var theme = "跟随系统"
  func mode(_ id: String) -> ZoomMode { modes[id] ?? zoomMode }
}
final class Wheel {
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var timer: Timer?
  private var prefs = Preferences()
  private var x = SmoothScroller(), y = SmoothScroller()
  private var lastTime = 0.0, rx = 0.0, ry = 0.0, steps = 0.0
  private var owner = "", lastZoom = 0.0
  private let marker: Int64 = 0x44_5057_4845_454c
  var action: ((Builtin) -> Void)?
  var media: ((Int, Bool) -> Bool)?
  private var buttons = Set<Int64>()
  var active: Bool { tap != nil }
  func apply(_ p: Preferences) {
    prefs = p
    x.configure(durationMs: p.duration)
    y.configure(durationMs: p.duration)
    reset()
    guard p.mouse || p.zoom || (p.display && p.media), AXIsProcessTrusted() else {
      stop()
      return
    }
    if tap != nil { return }
    let mask = [CGEventType.scrollWheel, .otherMouseDown, .otherMouseUp].reduce(
      CGEventMask(1 << 14)
    ) { $0 | 1 << $1.rawValue }
    guard
      let t = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask,
        callback: { _, type, event, ptr in
          let engine = Unmanaged<Wheel>.fromOpaque(ptr!).takeUnretainedValue()
          if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = engine.tap { CGEvent.tapEnable(tap: tap, enable: true) }
          } else if engine.handle(type, event) {
            return nil
          }
          return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
    else { return }
    tap = t
    source = CFMachPortCreateRunLoopSource(nil, t, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: t, enable: true)
  }
  func stop() {
    reset()
    buttons.removeAll()
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    if let tap { CFMachPortInvalidate(tap) }
    source = nil
    tap = nil
  }
  deinit { stop() }
  private func reset() {
    x.reset()
    y.reset()
    rx = 0
    ry = 0
    steps = 0
    timer?.invalidate()
    timer = nil
  }
  private func handle(_ type: CGEventType, _ e: CGEvent) -> Bool {
    guard e.getIntegerValueField(.eventSourceUserData) != marker else { return false }
    if type.rawValue == 14 {
      guard prefs.media && prefs.display, let event = NSEvent(cgEvent: e),
        event.subtype.rawValue == 8
      else { return false }
      let code = (event.data1 >> 16) & 0xffff
      let down = ((event.data1 >> 8) & 0xff) == 0xA
      let repeated = event.data1 & 1 != 0
      return media?(code, down && !(code == 7 && repeated)) ?? false
    }
    if type != .scrollWheel {
      let b = e.getIntegerValueField(.mouseEventButtonNumber)
      if type == .otherMouseUp { return buttons.remove(b) != nil }
      guard prefs.mouse, prefs.side, b == 3 || b == 4 else { return false }
      if prefs.zoom && (prefs.trigger == .back && b == 3 || prefs.trigger == .forward && b == 4) {
        return false
      }
      let mapping = b == 3 ? prefs.back : prefs.forward
      switch mapping {
      case .back: key(33)
      case .forward: key(30)
      case .pass: return false
      case .smooth, .pin:
        DispatchQueue.main.async { [weak self] in self?.action?(mapping == .pin ? .pin : .smooth) }
      }
      buttons.insert(b)
      return true
    }
    let continuous = e.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
    let wantsZoom = prefs.zoom && prefs.trigger.matches(e.flags)
    if !wantsZoom && !prefs.mouse { return false }
    if continuous && !(wantsZoom && prefs.continuous) { return false }
    let pid = pid_t(truncatingIfNeeded: e.getIntegerValueField(.eventTargetUnixProcessID))
    let id =
      (pid > 1 ? AppResolver.bundleIdentifier(of: pid) : nil) ?? AppResolver.bundleIdentifier(
        at: e.location) ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
    if id != owner {
      reset()
      owner = id
    }
    let dy = Double(e.getIntegerValueField(.scrollWheelEventDeltaAxis1))
    let dx = Double(e.getIntegerValueField(.scrollWheelEventDeltaAxis2))
    if wantsZoom {
      let mode = prefs.mode(id)
      guard mode != .off else { return false }
      if !prefs.inertia && e.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0 {
        return true
      }
      let amount =
        (continuous ? Double(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)) / 12 : dy)
        * prefs.power * (prefs.invertZoom ? -1 : 1)
      guard amount != 0 else { return false }
      if timer != nil { reset() }
      if mode == .keys {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastZoom > 0.45 || steps * amount < 0 { steps = 0 }
        lastZoom = now
        steps += amount
        for _ in 0..<min(Int(abs(steps)), 4) { key(steps > 0 ? 24 : 27) }
        steps.formTruncatingRemainder(dividingBy: 1)
      } else {
        return pinch(e, amount)
      }
      return true
    }
    guard prefs.bypass?.matches(e.flags) != true, prefs.mouse, !prefs.exceptions.contains(id),
      !continuous,
      dy != 0 && prefs.vertical || dx != 0 && prefs.horizontal,
      (dy == 0 || prefs.vertical) && (dx == 0 || prefs.horizontal)
    else { return false }
    if !prefs.smooth {
      guard prefs.reverse else { return false }
      for field: CGEventField in [
        .scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2, .scrollWheelEventPointDeltaAxis1,
        .scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis1,
        .scrollWheelEventFixedPtDeltaAxis2,
      ] {
        e.setIntegerValueField(field, value: 0 &- e.getIntegerValueField(field))
      }
      return false
    }
    let scale =
      prefs.speed * prefs.rate * (prefs.accelerate?.matches(e.flags) == true ? 2.0 : 1.0)
      * (prefs.reverse ? -1 : 1)
    if max(abs(dx), abs(dy)) * abs(scale) < prefs.dead { return true }
    let flip = prefs.swap?.matches(e.flags) == true
    var ax = dx
    var ay = dy
    if flip { swap(&ax, &ay) }
    if y.pending * ay * scale < 0 { y.reset() }
    if x.pending * ax * scale < 0 { x.reset() }
    x.feed(ax * scale)
    y.feed(ay * scale)
    if timer == nil {
      lastTime = ProcessInfo.processInfo.systemUptime
      let t = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in self?.tick() }
      timer = t
      RunLoop.main.add(t, forMode: .common)
    }
    return true
  }
  private func tick() {
    let now = ProcessInfo.processInfo.systemUptime
    let dt = (now - lastTime) * 1000
    lastTime = now
    rx += x.advance(dtMs: dt)
    ry += y.advance(dtMs: dt)
    let ix = Int32(clamping: Int(rx.rounded()))
    let iy = Int32(clamping: Int(ry.rounded()))
    rx -= Double(ix)
    ry -= Double(iy)
    if ix != 0 || iy != 0,
      let ev = CGEvent(
        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: iy, wheel2: ix,
        wheel3: 0)
    {
      ev.setIntegerValueField(.eventSourceUserData, value: marker)
      ev.post(tap: .cgSessionEventTap)
    }
    if !x.isActive && !y.isActive {
      timer?.invalidate()
      timer = nil
    }
  }
  private func key(_ code: CGKeyCode) {
    for down in [true, false] {
      let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
      e?.flags = .maskCommand
      e?.post(tap: .cgSessionEventTap)
    }
  }
  // ScrollToZoom, STZStateManager.c and CGEventSPI.h, adapted to Swift.
  private func pinch(_ wheel: CGEvent, _ amount: Double) -> Bool {
    guard let kind = CGEventType(rawValue: 29), let hid = CGEventField(rawValue: 110),
      let phase = CGEventField(rawValue: 132), let zoom = CGEventField(rawValue: 113)
    else { return false }
    for step: Int64 in [1, 2, 4] {
      guard let e = CGEvent(source: nil) else { return false }
      e.type = kind
      e.location = wheel.location
      e.flags = []
      e.setIntegerValueField(hid, value: 8)
      e.setIntegerValueField(phase, value: step)
      e.setDoubleValueField(zoom, value: step == 2 ? min(0.65, max(-0.65, amount * 0.08)) : 0)
      e.post(tap: .cgSessionEventTap)
    }
    return true
  }
}
