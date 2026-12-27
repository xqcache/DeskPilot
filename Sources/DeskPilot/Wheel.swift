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
final class Wheel {
  let devices = MouseDevices(), usage = MouseUsage()
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var timer: Timer?
  private var prefs = MouseRuntime()
  private var x = SmoothScroller(), y = SmoothScroller()
  private var lastTime = 0.0, rx = 0.0, ry = 0.0, steps = 0.0
  private var owner = "", lastZoom = 0.0
  private let marker: Int64 = 0x44_5057_4845_454c

  var runRule: ((Rule) -> Void)?
  var pause: (() -> Void)?
  var media: ((Int, Bool) -> Bool)?
  var recording: (() -> Bool)?
  var learned: ((String, Int) -> Void)?
  private let hud = GestureHUD()
  private var epoch = 0
  private var scrollTarget = MouseTarget()
  private var config: MouseConfig { prefs.config }
  private final class Press {
    let id: Int, target: MouseTarget, scope: MouseScope, profile: MouseProfile, plan: MousePlan,
      origin: CGPoint
    var direction: Int?, delta = CGPoint.zero, used = false, gesture = false
    var timer: Timer?
    init(
      _ id: Int, _ scope: MouseScope, _ target: MouseTarget, _ p: MouseProfile, _ point: CGPoint,
      _ mods: UInt32
    ) {
      self.id = id
      self.scope = scope
      self.target = target
      profile = p
      origin = point
      plan = p.mapping == true ? p.plan(id, mods: mods) : MousePlan()
    }
    deinit { timer?.invalidate() }
  }
  private var held = [Int: Press](), pending = [Int: Press]()
  private var swallowed = Set<Int>()
  private var gesture: Press? { held.values.first(where: { $0.gesture }) }
  var active: Bool { tap != nil }
  init(preview: MouseRuntime = MouseRuntime()) { prefs = preview }
  func cancel() {
    epoch += 1
    for p in Array(held.values) + Array(pending.values) { p.timer?.invalidate() }
    held.removeAll()
    pending.removeAll()
    hud.hide()
    reset()
  }
  func apply(_ p: MouseRuntime) {
    if prefs.mouse != p.mouse || prefs.zoom != p.zoom || prefs.config != p.config {
      cancel()
    }
    prefs = p
    devices.onTest = { [weak self] in
      self?.cancel()
      self?.devices.syncLinks()
    }
    devices.lost = { [weak self] in self?.cancel() }
    devices.vendorPress = { [weak self] model, key, down in
      guard let self, self.prefs.mouse, let e = CGEvent(source: nil) else { return }
      _ = self.button(key, down: down, model: model, e: e)
    }
    if p.mouse && config.record { usage.load() }
    if !p.mouse { devices.testing = false }
    if p.mouse && CGPreflightListenEventAccess() { devices.start() }
    devices.configure(config, active: p.mouse && AXIsProcessTrusted())
    guard p.mouse || p.media, AXIsProcessTrusted() else {
      detach()
      return
    }
    if tap != nil { return }
    let mask = [
      CGEventType.scrollWheel, .otherMouseDown, .otherMouseUp, .leftMouseDown, .leftMouseUp,
      .rightMouseDown, .rightMouseUp, .mouseMoved, .otherMouseDragged, .leftMouseDragged,
      .rightMouseDragged, .keyDown,
    ].reduce(CGEventMask(1 << 14)) { $0 | 1 << $1.rawValue }
    guard
      let t = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask,
        callback: { _, type, event, ptr in
          let engine = Unmanaged<Wheel>.fromOpaque(ptr!).takeUnretainedValue()
          if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            engine.cancel()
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
    cancel()
    detach()
    devices.stop()
    usage.flush()
  }
  private func detach() {
    reset()
    swallowed.removeAll()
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
  private func execute(_ a: MouseAction, _ target: MouseTarget, _ press: Press? = nil) {
    if a == .disabled || a == .run(.none) { return }
    let token = epoch
    Task { @MainActor [weak self] in
      guard let self, self.epoch == token, self.prefs.mouse, !self.devices.testing,
        self.recording?() != true
      else { return }
      if let combo = a.shortcut(target.app) {
        guard await target.focus(), self.epoch == token else { return }
        InputEvents.tap(combo)
      } else if a == .native, let p = press, p.id < 32, p.id >= 0,
        let button = CGMouseButton(rawValue: UInt32(p.id))
      {
        let types: [CGEventType] =
          p.id == 0
          ? [.leftMouseDown, .leftMouseUp]
          : p.id == 1 ? [.rightMouseDown, .rightMouseUp] : [.otherMouseDown, .otherMouseUp]
        guard MouseTarget.at(p.origin, fresh: true) == target else { return }
        for type in types {
          let event = CGEvent(
            mouseEventSource: nil, mouseType: type, mouseCursorPosition: p.origin,
            mouseButton: button)
          event?.setIntegerValueField(.eventSourceUserData, value: self.marker)
          event?.post(tap: .cgSessionEventTap)
        }
      } else if case .run(.rule(let rule)) = a {
        if rule.kind == .builtin && rule.builtin == .pin {
          guard await target.focus(), self.epoch == token else { return }
        }
        self.runRule?(rule)
      } else if case .run(.system(let system)) = a {
        if [.clearInput, .context, .mission, .desktop].contains(system) {
          guard await target.focus(), self.epoch == token else { return }
        }
        InputEvents.perform(system)
      }
    }
  }
  private func sample(_ id: Int, _ model: String) {
    devices.last = id
    devices.observed.insert(id)
    if !model.isEmpty && config.learned[model]?.contains(id) != true {
      DispatchQueue.main.async { [weak self] in self?.learned?(model, id) }
    }
  }
  private func trigger(_ t: Trigger) -> Int? {
    switch t {
    case .middle: return 2
    case .back: return 3
    case .forward: return 4
    default: return nil
    }
  }
  static func mods(_ flags: CGEventFlags) -> UInt32 {
    var result: UInt32 = 0
    if flags.contains(.maskCommand) { result |= Combo.cmd }
    if flags.contains(.maskControl) { result |= Combo.ctrl }
    if flags.contains(.maskAlternate) { result |= Combo.opt }
    if flags.contains(.maskShift) { result |= Combo.shift }
    return result
  }
  private func button(_ id: Int, down: Bool, model: String, e: CGEvent) -> Bool {
    if !down {
      let block = swallowed.remove(id) != nil
      if let p = held.removeValue(forKey: id) { release(p) }
      return block
    }
    guard prefs.mouse else { return false }
    if timer != nil { reset() }
    if id < 2 && config.protect && !devices.testing && !config.record { return false }
    let target = MouseTarget.at(e.location, fresh: true)
    if devices.testing {
      sample(id, model)
      if id < 2 && target.pid == getpid() { return false }
      swallowed.insert(id)
      return true
    }
    if target.pid == getpid() && id < 2 { return false }
    let scope = MouseScope(model: model, app: target.app)
    devices.latestApp = target.app
    devices.latestModel = model
    if config.record { usage.add(scope, key: id) }
    if id < 2 && config.protect { return false }
    let profile = config.resolved(scope)
    let p = Press(id, scope, target, profile, e.location, Self.mods(e.flags))
    p.gesture = profile.gestures == true && profile.gestureButton == id
    let zoomButton = prefs.zoom && profile.zoomMode != .off && trigger(profile.trigger!) == id
    guard !p.plan.pureNative || p.gesture || zoomButton else { return false }
    held[id] = p
    swallowed.insert(id)
    if !p.gesture && !zoomButton && (p.plan.repeating || p.plan.hold != .run(.none)) {
      let delay = p.plan.repeating ? config.delayMS : config.holdMS
      p.timer = Timer.scheduledTimer(withTimeInterval: Double(delay) / 1000, repeats: false) {
        [weak self, weak p] _ in
        guard let self, let p, !p.used, self.held[id] === p else { return }
        p.used = true
        self.execute(p.plan.repeating ? p.plan.single : p.plan.hold, p.target, p)
        if p.plan.repeating {
          p.timer = Timer.scheduledTimer(
            withTimeInterval: Double(self.config.intervalMS) / 1000, repeats: true
          ) { [weak self, weak p] _ in
            if let p { self?.execute(p.plan.single, p.target, p) }
          }
        }
      }
    }
    return true
  }
  private func release(_ p: Press) {
    p.timer?.invalidate()
    if p.gesture { hud.hide() }
    guard !p.used else { return }
    if let d = p.direction {
      if let a = p.profile.actions["g\(d)"], a != .run(.none) {
        execute(a, p.target)
        if config.record { usage.add(p.scope, gesture: 1) }
      }
      return
    }
    if p.plan.double == .run(.none) {
      execute(p.plan.single, p.target, p)
      return
    }
    if let prev = pending.removeValue(forKey: p.id) {
      prev.timer?.invalidate()
      if prev.target == p.target && prev.scope == p.scope && prev.plan.double == p.plan.double {
        execute(p.plan.double, p.target, p)
        return
      }
      execute(prev.plan.single, prev.target, prev)
    }
    pending[p.id] = p
    p.timer = Timer.scheduledTimer(withTimeInterval: Double(config.doubleMS) / 1000, repeats: false)
    { [weak self, weak p] _ in
      guard let self, let p, self.pending[p.id] === p else { return }
      self.pending[p.id] = nil
      self.execute(p.plan.single, p.target, p)
    }
  }
  private func move(_ e: CGEvent) -> Bool {
    guard let p = gesture, !p.used else { return false }
    p.delta.x += CGFloat(e.getIntegerValueField(.mouseEventDeltaX))
    p.delta.y += CGFloat(e.getIntegerValueField(.mouseEventDeltaY))
    let d = MouseKey.direction(p.delta, threshold: p.profile.threshold!)
    if d != p.direction {
      p.direction = d
      if d != nil && p.profile.hud == true { hud.show(p.profile, d) } else { hud.hide() }
    }
    return p.profile.freeze == true
  }
  func handle(
    _ type: CGEventType, _ e: CGEvent, targetAt: (CGPoint) -> MouseTarget = { MouseTarget.at($0) }
  ) -> Bool {
    guard e.getIntegerValueField(.eventSourceUserData) != marker else { return false }
    if type == .keyDown {
      guard prefs.mouse else { return false }
      let code = e.getIntegerValueField(.keyboardEventKeycode)
      if code == 53 && Self.mods(e.flags) == 0 && (devices.testing || gesture != nil) {
        devices.testing = false
        cancel()
        return true
      }
      if code == config.emergency.code && Self.mods(e.flags) == config.emergency.modifiers
        && recording?() != true
      {
        cancel()
        DispatchQueue.main.async { [weak self] in self?.pause?() }
        return true
      }
      return false
    }
    if type == .mouseMoved || type == .otherMouseDragged || type == .leftMouseDragged
      || type == .rightMouseDragged
    {
      if type != .mouseMoved && timer != nil { reset() }
      if gesture != nil { return move(e) }
      if type == .mouseMoved && prefs.mouse { devices.track(e) }
      return type != .mouseMoved
        && swallowed.contains(Int(e.getIntegerValueField(.mouseEventButtonNumber)))
    }

    if type.rawValue == 14 {
      guard prefs.media, let event = NSEvent(cgEvent: e),
        event.subtype.rawValue == 8
      else { return false }
      let code = (event.data1 >> 16) & 0xffff
      let down = ((event.data1 >> 8) & 0xff) == 0xA
      let repeated = event.data1 & 1 != 0
      return media?(code, down && !(code == 7 && repeated)) ?? false
    }

    if type != .scrollWheel {
      let key = Int(e.getIntegerValueField(.mouseEventButtonNumber))
      let down = type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown
      return button(key, down: down, model: devices.model(e, key: key), e: e)
    }
    guard self.prefs.mouse else { return false }
    let precise = e.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
    let dy = Double(e.getIntegerValueField(.scrollWheelEventDeltaAxis1))
    let dx = Double(e.getIntegerValueField(.scrollWheelEventDeltaAxis2))
    guard dx != 0 || dy != 0 else { return false }
    let id =
      abs(dx) > abs(dy)
      ? (dx > 0 ? MouseKey.left : MouseKey.right) : (dy > 0 ? MouseKey.up : MouseKey.down)
    let model = devices.model(e, key: -1)
    let continuous = precise && model.isEmpty
    if devices.testing {
      if !continuous { sample(id, model) }
      return !continuous
    }
    let lock = held.values.first {
      $0.scope.model == model && $0.id == trigger($0.profile.trigger!)
    }
    let target = lock?.target ?? targetAt(e.location)
    let scope = MouseScope(model: model, app: target.app)
    let profile = config.resolved(scope)
    let prefs = ScrollSettings(profile)
    let wantsZoom = self.prefs.zoom && (lock != nil || prefs.trigger.matches(e.flags))
    if continuous && !(wantsZoom && prefs.continuous) {
      if timer != nil { reset() }
      return false
    }
    devices.latestApp = target.app
    devices.latestModel = model
    if scope.id != owner || scrollTarget != target {
      reset()
      owner = scope.id
      scrollTarget = target
    }
    x.configure(durationMs: prefs.duration)
    y.configure(durationMs: prefs.duration)
    if config.record && !continuous { usage.add(scope, steps: Int(max(abs(dx), abs(dy)))) }
    if wantsZoom {
      if timer != nil { reset() }
      let mode = prefs.zoomMode
      guard mode != .off else { return false }
      if config.record && dy != 0 { usage.add(scope, zoom: 1) }
      lock?.used = true
      hud.hide()
      if !prefs.inertia && e.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0 {
        return true
      }
      let amount =
        (continuous ? Double(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)) / 12 : dy)
        * prefs.power * (prefs.invertZoom ? -1 : 1)
      guard amount != 0 else { return false }
      if mode == .keys {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastZoom > 0.45 || steps * amount < 0 { steps = 0 }
        lastZoom = now
        steps += amount
        for _ in 0..<min(Int(abs(steps)), 4) {
          execute(.run(.key(Combo(steps > 0 ? 24 : 27, Combo.cmd))), target)
        }
        steps.formTruncatingRemainder(dividingBy: 1)
      } else {
        return pinch(e, amount)
      }
      return true
    }
    let action = profile.plan(id, mods: Self.mods(e.flags)).single
    if profile.mapping == true && action != .native && !continuous {
      if timer != nil { reset() }
      execute(action, target)
      return true
    }
    guard prefs.bypass?.matches(e.flags) != true, self.prefs.mouse,
      !continuous,
      dy != 0 && prefs.vertical || dx != 0 && prefs.horizontal,
      (dy == 0 || prefs.vertical) && (dx == 0 || prefs.horizontal)
    else {
      if timer != nil { reset() }
      return false
    }
    if !prefs.smooth {
      if timer != nil { reset() }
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
    nextScrollEvent(dtMs: dt)?.post(tap: .cgSessionEventTap)
  }
  func nextScrollEvent(
    dtMs: Double, targetAt: (CGPoint) -> MouseTarget = { MouseTarget.at($0) }
  ) -> CGEvent? {
    guard timer != nil else { return nil }
    rx += x.advance(dtMs: dtMs)
    ry += y.advance(dtMs: dtMs)
    let ix = Int32(clamping: Int(rx.rounded()))
    let iy = Int32(clamping: Int(ry.rounded()))
    rx -= Double(ix)
    ry -= Double(iy)
    if !x.isActive && !y.isActive {
      timer?.invalidate()
      timer = nil
    }
    guard ix != 0 || iy != 0,
      let ev = CGEvent(
        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: iy, wheel2: ix,
        wheel3: 0)
    else { return nil }
    // Keep Quartz’s live cursor position. Replaying the wheel-down coordinates
    // on every frame fights physical mouse movement during the scroll tail.
    guard targetAt(ev.location) == scrollTarget else {
      reset()
      return nil
    }
    ev.setIntegerValueField(.eventSourceUserData, value: marker)
    return ev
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
