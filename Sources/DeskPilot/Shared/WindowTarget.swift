import AppKit

// Resolve only a unique AX window for this PID and CGWindowID. No title matching.
struct WindowTarget {
  let id: CGWindowID
  let pid: pid_t
  var current: CGRect? {
    guard let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
      let row = rows.first, row[kCGWindowOwnerPID as String] as? pid_t == pid,
      let rect = row[kCGWindowBounds as String] as? NSDictionary
    else { return nil }
    return CGRect(dictionaryRepresentation: rect)
  }
  static func near(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2 && abs(a.width - b.width) <= 2
      && abs(a.height - b.height) <= 2
  }
  static func frame(_ element: AXUIElement) -> CGRect? {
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
  static func find(_ pid: pid_t, at rect: CGRect) -> AXUIElement? {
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
      return Self.near(frame, rect)
    }
    guard matches.count == 1, let w = matches.first else { return nil }
    AXUIElementSetMessagingTimeout(w, 0.25)
    return w
  }
  // Resolve the exact AX control before handing off the window. Never send a
  // keystroke to the frontmost app, which may have changed in the meantime.
  func sourceWindow(matching known: AXUIElement? = nil) throws -> AXUIElement {
    guard AXIsProcessTrusted() else { throw Issue(L("请先在系统设置中允许 DeskPilot 使用辅助功能。")) }
    guard let rect = current, let window = Self.find(pid, at: rect),
      known.map({ CFEqual($0, window) }) ?? true,
      let rows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]]
    else { throw Issue(L("无法唯一定位原窗口，请检查是否有同一应用的窗口完全重叠。")) }
    let matches = rows.filter { row in
      guard row[kCGWindowOwnerPID as String] as? pid_t == pid,
        row[kCGWindowLayer as String] as? Int == 0,
        let bounds = row[kCGWindowBounds as String] as? NSDictionary,
        let other = CGRect(dictionaryRepresentation: bounds)
      else { return false }
      return Self.near(other, rect)
    }
    guard matches.count == 1, matches.first?[kCGWindowNumber as String] as? CGWindowID == id
    else { throw Issue(L("无法确认目标窗口，请先将重叠的窗口分开。")) }
    return window
  }

  static func canSet(_ key: String, on window: AXUIElement) -> Bool {
    var flag = DarwinBoolean(false)
    return AXUIElementIsAttributeSettable(window, key as CFString, &flag) == .success
      && flag.boolValue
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
}
