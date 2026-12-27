import AppKit
import ApplicationServices
import Darwin

enum PinGeometry {
  // Both ScreenCaptureKit and the accessibility API use a top-left origin in points.
  static func appKit(_ frame: CGRect, top: CGFloat) -> CGRect {
    CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
  }
  static var top: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }
  static var displays: [CGRect] { NSScreen.screens.map { appKit($0.frame, top: top) } }
  static func parkingPoint(for source: CGRect, displays: [CGRect], slot: Int = 0) -> CGPoint {
    let left = min(source.minX, displays.map(\.minX).min() ?? 0)
    let bottom = max(source.maxY, displays.map(\.maxY).max() ?? 0)
    return CGPoint(x: left - source.width - 256 - CGFloat(slot) * 24, y: bottom + 256)
  }
  static func recoveryPoint(for source: CGRect, displays: [CGRect]) -> CGPoint {
    guard !overlaps(source, displays: displays), let main = displays.first else {
      return source.origin
    }
    return CGPoint(
      x: main.minX + max(0, (main.width - source.width) / 2),
      y: main.minY + max(32, (main.height - source.height) / 2))
  }
  static func overlaps(_ frame: CGRect, displays: [CGRect]) -> Bool {
    displays.contains { $0.intersects(frame) }
  }
  // AX uses a top-left origin. Move the growing axes first, then resize,
  // then move the shrinking axes. Every intermediate rect fits in the union.
  static func preResizeOrigin(from old: CGRect, to next: CGRect) -> CGPoint {
    CGPoint(
      x: next.width > old.width ? next.minX : old.minX,
      y: next.height > old.height ? next.minY : old.minY)
  }
  static func anchoredOrigin(target: CGRect, actual: CGSize, edge: PinBorder) -> CGPoint {
    CGPoint(
      x: edge.contains(.left) ? target.maxX - actual.width : target.minX,
      y: edge.contains(.top) ? target.maxY - actual.height : target.minY)
  }
  static func near(_ a: CGRect, _ b: CGRect) -> Bool { WindowTarget.near(a, b) }
}

enum PinWindowAction {
  case close, minimize

  var attribute: String { self == .close ? kAXCloseButtonAttribute : kAXMinimizeButtonAttribute }
  var verb: String { self == .close ? L("关闭") : L("最小化") }

  // Only resolution can be retried. Even a timed-out press may have reached
  // the app, which can open a save sheet or veto the close.
  @MainActor func perform(
    resolve: () throws -> () -> AXError, completed: () -> Bool
  ) async throws {
    let delays = [50, 90, 160]
    for delay in delays {
      try await Task.sleep(for: .milliseconds(delay))
      if completed() { return }
      let press: () -> AXError
      do {
        press = try resolve()
      } catch {
        if delay == delays.last { throw error }
        continue
      }
      let status = press()
      guard status != .success else { return }
      for wait in [60, 120, 240, 400] {
        try await Task.sleep(for: .milliseconds(wait))
        if completed() { return }
      }
      throw Issue(L("未确认原窗口是否已") + verb + L("，请在原窗口中检查（AX ") + String(status.rawValue) + "）。")
    }
  }
}

// No title-based guesses. Only a single matching window of the same process
// may move. Keep enough geometry to undo that move after an interrupted session.
final class PinPlacement {
  struct Record: Codable {
    let id: CGWindowID
    let pid: pid_t
    let launch: Date
    let original: CGRect
    let parked: CGRect
  }
  static let key = "DeskPilot.pendingWindowPositions"
  private static let testing = CommandLine.arguments.dropFirst().first == "--check-pin"
  private static var fixtureRecords = [Record]()
  private static var records: [Record] {
    get {
      if testing { return fixtureRecords }
      guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
      return (try? JSONDecoder().decode([Record].self, from: data)) ?? []
    }
    set {
      if testing {
        fixtureRecords = newValue
        return
      }
      if newValue.isEmpty {
        UserDefaults.standard.removeObject(forKey: key)
      } else if let data = try? JSONEncoder().encode(newValue) {
        UserDefaults.standard.set(data, forKey: key)
      }
    }
  }
  let id: CGWindowID
  let pid: pid_t
  private var moved: AXUIElement?
  private var saved: Record?
  init(id: CGWindowID, pid: pid_t) {
    self.id = id
    self.pid = pid
  }
  private var targetWindow: WindowTarget { WindowTarget(id: id, pid: pid) }
  var current: CGRect? { targetWindow.current }
  func sourceWindow() throws -> AXUIElement {
    try targetWindow.sourceWindow(matching: moved ?? linked)
  }
  func raise(_ window: AXUIElement, activate: Bool) {
    targetWindow.raise(window, activate: activate)
  }
  // LaunchServices can omit the launch date for GUI processes started
  // directly from a shell. Use the process start time to guard against PID reuse.
  private static func startDate(_ pid: pid_t) -> Date? {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    if proc_pidinfo(pid, Int32(PROC_PIDTBSDINFO), 0, &info, size) == size, info.pbi_start_tvsec > 0
    {
      return Date(
        timeIntervalSince1970: Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec)
          / 1_000_000)
    }
    return NSRunningApplication(processIdentifier: pid)?.launchDate
  }
  @MainActor func perform(_ action: PinWindowAction, on original: AXUIElement) async throws {
    try await action.perform {
      // Activation can replace title-bar controls. Check the original AX
      // identity as well as the PID and CGWindowID after the handoff.
      let window = try targetWindow.sourceWindow(matching: original)
      guard let control = button(action.attribute, on: window) else {
        throw Issue(L("原窗口的") + action.verb + L("按钮不可用。"))
      }
      AXUIElementSetMessagingTimeout(control, 0.5)
      return { AXUIElementPerformAction(control, kAXPressAction as CFString) }
    } completed: {
      guard let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]]
      else { return false }
      guard let row = rows.first, row[kCGWindowOwnerPID as String] as? pid_t == pid else {
        return true  // The original window or its process is gone.
      }
      if action == .minimize {
        var minimized: CFTypeRef?
        return AXUIElementCopyAttributeValue(original, kAXMinimizedAttribute as CFString, &minimized)
          == .success && minimized as? Bool == true
      }
      // AppKit may retain a closed window. Off-screen alone is insufficient
      // because a parked or hidden window can still be open.
      guard row[kCGWindowIsOnscreen as String] as? Bool != true else { return false }
      var value: CFTypeRef?
      let app = AXUIElementCreateApplication(pid)
      AXUIElementSetMessagingTimeout(app, 0.25)
      guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
        let windows = value as? [AXUIElement] else { return false }
      return !windows.contains { CFEqual($0, original) }
    }
  }

  private func button(_ attribute: String, on window: AXUIElement) -> AXUIElement? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(window, attribute as CFString, &value) == .success,
      let value, CFGetTypeID(value) == AXUIElementGetTypeID()
    else { return nil }
    let button = value as! AXUIElement
    var owner: pid_t = 0
    var parent: CFTypeRef?
    var enabled: CFTypeRef?
    guard AXUIElementGetPid(button, &owner) == .success, owner == pid,
      AXUIElementCopyAttributeValue(button, kAXEnabledAttribute as CFString, &enabled) == .success,
      enabled as? Bool == true
    else { return nil }
    if AXUIElementCopyAttributeValue(button, kAXWindowAttribute as CFString, &parent) == .success,
      let parent, !CFEqual(parent, window)
    {
      return nil
    }
    return button
  }

  func supportsResizing(_ window: AXUIElement) -> Bool {
    WindowTarget.canSet(kAXSizeAttribute, on: window)
      && WindowTarget.canSet(kAXPositionAttribute, on: window)
  }
  private static func setFrame(_ target: CGRect, of window: AXUIElement, edge: PinBorder = [])
    -> CGRect?
  {
    guard let old = WindowTarget.frame(window) else { return nil }
    var actual = old
    if old.size != target.size, WindowTarget.canSet(kAXSizeAttribute, on: window) {
      let origin = PinGeometry.preResizeOrigin(from: old, to: target)
      if origin != old.origin, !move(window, to: origin) { return nil }
      var size = target.size
      if let value = AXValueCreate(.cgSize, &size) {
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
      }
      guard let resized = WindowTarget.frame(window) else { return nil }
      actual = resized
    }
    // A window can impose a minimum size or snap to text cell increments.
    let origin = PinGeometry.anchoredOrigin(target: target, actual: actual.size, edge: edge)
    if actual.origin == origin { return actual }
    move(window, to: origin)
    return WindowTarget.frame(window)
  }
  @discardableResult private static func move(_ window: AXUIElement, to position: CGPoint) -> Bool {
    var position = position
    guard let value = AXValueCreate(.cgPoint, &position) else { return false }
    let code = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
    return code == .success
  }
  private var linked: AXUIElement?
  private var linkedOrigin: CGRect?
  // Keep the original AX identity throughout a drag. WindowServer may still
  // report the previous frame while the AX call has already completed.
  func follow(_ target: CGRect, edge: PinBorder, verified: AXUIElement? = nil) -> CGRect? {
    guard moved == nil, AXIsProcessTrusted(),
      PinGeometry.overlaps(target, displays: PinGeometry.displays)
    else { return nil }
    if linked == nil {
      guard let start = current, let window = verified ?? WindowTarget.find(pid, at: start),
        let actual = WindowTarget.frame(window), WindowTarget.near(actual, start)
      else { return nil }
      linked = window
      linkedOrigin = start
    }
    guard let window = linked else { return nil }
    if !edge.isEmpty && !WindowTarget.canSet(kAXSizeAttribute, on: window) { return nil }
    return Self.setFrame(target, of: window, edge: edge)
  }

  // An application that allows offscreen windows can reflow there as well.
  // Never bring it back on screen just to implement the green button.
  func resizeParked(_ size: CGSize) -> CGSize? {
    guard let window = moved, let record = saved, let previous = WindowTarget.frame(window) else {
      return nil
    }
    if previous.size == size { return size }
    guard let result = Self.setFrame(CGRect(origin: previous.origin, size: size), of: window) else {
      return nil
    }
    let updated = Record(
      id: id, pid: pid, launch: record.launch, original: record.original, parked: result)
    saved = updated
    Self.records = Self.records.filter { $0.id != id } + [updated]
    return result.size
  }

  // On an explicit unpin hand off at the last visible frame. AXRaise is a
  // single ordering operation. The original retains its own normal window level.
  func unpin(at target: CGRect, activate: Bool = true) {
    let source = current
    let candidate = moved ?? linked ?? source.flatMap { WindowTarget.find(pid, at: $0) }
    guard let window = candidate, let source, let actual = WindowTarget.frame(window),
      WindowTarget.near(actual, source)
    else {
      restore()
      if source != nil && activate && !AXIsProcessTrusted() {
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
      }
      return
    }
    var destination = target
    destination.origin = PinGeometry.recoveryPoint(for: target, displays: PinGeometry.displays)
    if let accepted = Self.setFrame(destination, of: window),
      PinGeometry.overlaps(accepted, displays: PinGeometry.displays)
    {
      if saved != nil { Self.records.removeAll { $0.id == id } }
      linked = nil
      linkedOrigin = nil
      moved = nil
      saved = nil
    } else {
      restore()
    }
    raise(window, activate: activate)
  }

  @discardableResult func park() -> Bool {
    let screens = PinGeometry.displays
    guard moved == nil, let rect = current, PinGeometry.overlaps(rect, displays: screens),
      let launch = Self.startDate(pid), let window = WindowTarget.find(pid, at: rect),
      WindowTarget.canSet(kAXPositionAttribute, on: window),
      let checked = current, WindowTarget.near(rect, checked)
    else { return false }
    let others = Self.records.filter { $0.id != id }
    var slot = 0
    var point = PinGeometry.parkingPoint(for: rect, displays: screens)
    while others.contains(where: { abs($0.parked.minX - point.x) < 4 }) {
      slot += 1
      point = PinGeometry.parkingPoint(for: rect, displays: screens, slot: slot)
    }
    func describe(_ parked: CGRect) -> Record {
      Record(id: id, pid: pid, launch: launch, original: rect, parked: parked)
    }
    let record = describe(CGRect(origin: point, size: rect.size))
    Self.records = others + [record]
    saved = record
    moved = window
    guard Self.move(window, to: point), let after = WindowTarget.frame(window),
      !PinGeometry.overlaps(after, displays: screens)
    else {
      restore()
      return false
    }
    // Apps may snap AX coordinates. Record the exact position for recovery.
    if after != record.parked {
      let actual = describe(after)
      saved = actual
      Self.records = others + [actual]
    }
    return true
  }
  func restore() {
    if let linked, let origin = linkedOrigin, let actual = WindowTarget.frame(linked),
      let source = current,
      WindowTarget.near(actual, source)
    {
      var target = origin
      target.origin = PinGeometry.recoveryPoint(for: origin, displays: PinGeometry.displays)
      _ = Self.setFrame(target, of: linked)
    }
    linked = nil
    linkedOrigin = nil
    guard let window = moved, let record = saved else { return }
    let target = PinGeometry.recoveryPoint(for: record.original, displays: PinGeometry.displays)
    let dest = CGRect(origin: target, size: record.original.size)
    if Self.setFrame(dest, of: window).map({
      PinGeometry.overlaps($0, displays: PinGeometry.displays)
    }) == true || current == nil {
      Self.records.removeAll { $0.id == id }
    }
    saved = nil
    moved = nil
  }
  static func recover(excluding active: Set<CGWindowID> = []) {
    guard AXIsProcessTrusted(), !records.isEmpty else { return }
    let screens = PinGeometry.displays
    records = records.filter { record in
      if active.contains(record.id) { return true }
      guard let launch = startDate(record.pid),
        abs(launch.timeIntervalSince(record.launch)) < 0.01,
        let frame = PinPlacement(id: record.id, pid: record.pid).current,
        WindowTarget.near(frame, record.parked)
      else { return false }
      guard let element = WindowTarget.find(record.pid, at: frame) else { return true }
      let origin = PinGeometry.recoveryPoint(for: record.original, displays: screens)
      guard let restored = setFrame(CGRect(origin: origin, size: record.original.size), of: element)
      else { return true }
      return !PinGeometry.overlaps(restored, displays: screens)
    }
  }
}
