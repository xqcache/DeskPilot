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
  static func near(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2 && abs(a.width - b.width) <= 2
      && abs(a.height - b.height) <= 2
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
  var current: CGRect? {
    guard let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
      let row = rows.first, row[kCGWindowOwnerPID as String] as? pid_t == pid,
      let rect = row[kCGWindowBounds as String] as? NSDictionary
    else { return nil }
    return CGRect(dictionaryRepresentation: rect)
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
  private static func frame(_ element: AXUIElement) -> CGRect? {
    var origin: CFTypeRef?
    var size: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &origin) == .success,
      AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
      let origin, let size, CFGetTypeID(origin) == AXValueGetTypeID(),
      CFGetTypeID(size) == AXValueGetTypeID()
    else { return nil }
    var rect = CGRect.zero
    guard AXValueGetValue(origin as! AXValue, .cgPoint, &rect.origin),
      AXValueGetValue(size as! AXValue, .cgSize, &rect.size)
    else { return nil }
    return rect
  }
  private static func find(_ pid: pid_t, at rect: CGRect) -> AXUIElement? {
    guard AXIsProcessTrusted() else { return nil }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.25)
    var result: CFTypeRef?
    let status = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &result)
    guard status == .success,
      let windows = result as? [AXUIElement]
    else { return nil }
    let matches = windows.filter { window in
      guard let frame = frame(window) else { return false }
      return PinGeometry.near(frame, rect)
    }
    guard matches.count == 1, let w = matches.first else { return nil }
    AXUIElementSetMessagingTimeout(w, 0.25)
    return w
  }
  // Resolve the exact AX control before handing off the window. Never send a
  // keystroke to the frontmost app, which may have changed in the meantime.
  func sourceWindow() throws -> AXUIElement {
    guard AXIsProcessTrusted() else { throw Issue("请先在系统设置中允许 DeskPilot 使用辅助功能。") }
    guard let rect = current, let window = Self.find(pid, at: rect),
      (moved ?? linked).map({ CFEqual($0, window) }) ?? true,
      let rows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]]
    else { throw Issue("无法唯一定位原窗口，请检查是否有同一应用的窗口完全重叠。") }
    let matches = rows.filter { row in
      guard row[kCGWindowOwnerPID as String] as? pid_t == pid,
        row[kCGWindowLayer as String] as? Int == 0,
        let bounds = row[kCGWindowBounds as String] as? NSDictionary,
        let other = CGRect(dictionaryRepresentation: bounds)
      else { return false }
      return PinGeometry.near(other, rect)
    }
    guard matches.count == 1, matches.first?[kCGWindowNumber as String] as? CGWindowID == id
    else { throw Issue("无法确认目标窗口，请先将重叠的窗口分开。") }
    return window
  }

  func button(_ attribute: String, on window: AXUIElement) -> AXUIElement? {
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
    Self.canSet(kAXSizeAttribute, on: window) && Self.canSet(kAXPositionAttribute, on: window)
  }
  private static func canSet(_ key: String, on window: AXUIElement) -> Bool {
    var flag = DarwinBoolean(false)
    return AXUIElementIsAttributeSettable(window, key as CFString, &flag) == .success
      && flag.boolValue
  }
  private static func setFrame(_ target: CGRect, of window: AXUIElement, edge: PinBorder = [])
    -> CGRect?
  {
    guard let old = frame(window) else { return nil }
    var actual = old
    if old.size != target.size, canSet(kAXSizeAttribute, on: window) {
      let origin = PinGeometry.preResizeOrigin(from: old, to: target)
      if origin != old.origin, !move(window, to: origin) { return nil }
      var size = target.size
      if let value = AXValueCreate(.cgSize, &size) {
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
      }
      guard let resized = frame(window) else { return nil }
      actual = resized
    }
    // A window can impose a minimum size or snap to text cell increments.
    let origin = PinGeometry.anchoredOrigin(target: target, actual: actual.size, edge: edge)
    if actual.origin == origin { return actual }
    move(window, to: origin)
    return frame(window)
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
      guard let start = current, let window = verified ?? Self.find(pid, at: start),
        let actual = Self.frame(window), PinGeometry.near(actual, start)
      else { return nil }
      linked = window
      linkedOrigin = start
    }
    guard let window = linked else { return nil }
    if !edge.isEmpty && !Self.canSet(kAXSizeAttribute, on: window) { return nil }
    return Self.setFrame(target, of: window, edge: edge)
  }

  // An application that allows offscreen windows can reflow there as well.
  // Never bring it back on screen just to implement the green button.
  func resizeParked(_ size: CGSize) -> CGSize? {
    guard let window = moved, let record = saved, let previous = Self.frame(window) else {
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
    let candidate = moved ?? linked ?? source.flatMap { Self.find(pid, at: $0) }
    guard let window = candidate, let source, let actual = Self.frame(window),
      PinGeometry.near(actual, source)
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

  func raise(_ window: AXUIElement, activate: Bool) {
    if activate {
      NSRunningApplication(processIdentifier: pid)?.activate(options: [])
      if Self.canSet(kAXMainAttribute, on: window) {
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
      }
    }
    AXUIElementPerformAction(window, kAXRaiseAction as CFString)
  }
  @discardableResult func park() -> Bool {
    let screens = PinGeometry.displays
    guard moved == nil, let rect = current, PinGeometry.overlaps(rect, displays: screens),
      let launch = Self.startDate(pid), let window = Self.find(pid, at: rect),
      Self.canSet(kAXPositionAttribute, on: window),
      let checked = current, PinGeometry.near(rect, checked)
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
    guard Self.move(window, to: point), let after = Self.frame(window),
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
    if let linked, let origin = linkedOrigin, let actual = Self.frame(linked), let source = current,
      PinGeometry.near(actual, source)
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
        PinGeometry.near(frame, record.parked)
      else { return false }
      guard let element = find(record.pid, at: frame) else { return true }
      let origin = PinGeometry.recoveryPoint(for: record.original, displays: screens)
      guard let restored = setFrame(CGRect(origin: origin, size: record.original.size), of: element)
      else { return true }
      return !PinGeometry.overlaps(restored, displays: screens)
    }
  }
}
