import AppKit

enum EditableText {
  static func accepts(role: String, subrole: String?, enabled: Bool, writable: Bool) -> Bool {
    (role == kAXTextFieldRole || role == kAXTextAreaRole)
      && subrole != kAXSecureTextFieldSubrole && enabled && writable
  }

  // Address only the focused editor. Never broadcast Select All + Delete,
  // which can select files, rows or other objects in a non-text context.
  @discardableResult static func clear() -> Bool {
    guard let target = NSWorkspace.shared.frontmostApplication else { return false }
    if target.processIdentifier == getpid() {
      guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return false }
      return clearEditor(editor)
    }
    guard target.isActive, AXIsProcessTrusted() else { return false }
    let app = AXUIElementCreateApplication(target.processIdentifier)
    AXUIElementSetMessagingTimeout(app, 0.25)
    guard let field = Accessibility.child(app, kAXFocusedUIElementAttribute) else { return false }
    var writable = DarwinBoolean(false)
    guard
      AXUIElementIsAttributeSettable(field, kAXValueAttribute as CFString, &writable) == .success,
      accepts(
        role: Accessibility.role(field),
        subrole: Accessibility.value(field, kAXSubroleAttribute) as? String,
        enabled: Accessibility.value(field, kAXEnabledAttribute) as? Bool == true,
        writable: writable.boolValue),
      target.isActive, Accessibility.child(app, kAXFocusedUIElementAttribute) == field
    else { return false }
    return AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, "" as CFString)
      == .success
  }

  @discardableResult static func clearEditor(_ editor: NSTextView) -> Bool {
    guard editor.isEditable, !(editor.delegate is NSSecureTextField),
      let storage = editor.textStorage
    else { return false }
    editor.insertText("", replacementRange: NSRange(location: 0, length: storage.length))
    return storage.length == 0
  }
}

enum InputEvents {
  // All synthetic pointer input shares one origin, including events posted at
  // the HID tap, which will reach the session tap again.
  private static let pointerMarker: Int64 = 0x44_5057_4845_454c
  static func tagPointer(_ event: CGEvent) {
    event.setIntegerValueField(.eventSourceUserData, value: pointerMarker)
  }
  static func isSyntheticPointer(_ event: CGEvent) -> Bool {
    event.getIntegerValueField(.eventSourceUserData) == pointerMarker
  }
  static func contextClick(at point: CGPoint, post: (CGEvent) -> Void) {
    guard let down = CGEvent(mouseEventSource: nil, mouseType: .rightMouseDown,
                             mouseCursorPosition: point, mouseButton: .right),
          let up = CGEvent(mouseEventSource: nil, mouseType: .rightMouseUp,
                           mouseCursorPosition: point, mouseButton: .right) else { return }
    for event in [down, up] {
      tagPointer(event)
      post(event)
    }
  }

  static func send(_ combo: Combo, down: Bool) {
    guard combo.code < 128,
      let event = CGEvent(
        keyboardEventSource: CGEventSource(stateID: .hidSystemState),
        virtualKey: CGKeyCode(combo.code), keyDown: down)
    else { return }
    var flags = CGEventFlags()
    for (m, f) in [
      (Combo.cmd, CGEventFlags.maskCommand), (Combo.ctrl, .maskControl),
      (Combo.opt, .maskAlternate), (Combo.shift, .maskShift),
    ] where combo.modifiers & m != 0 { flags.insert(f) }
    let modifier: [UInt32: CGEventFlags] = [
      63: .maskSecondaryFn, 54: [.maskCommand, CGEventFlags(rawValue: 16)],
      55: [.maskCommand, CGEventFlags(rawValue: 8)],
      58: [.maskAlternate, CGEventFlags(rawValue: 32)],
      61: [.maskAlternate, CGEventFlags(rawValue: 64)],
    ]
    if let mask = modifier[combo.code] {
      event.type = .flagsChanged
      flags = down ? mask : []
    }
    event.flags = flags
    event.post(tap: .cghidEventTap)
  }
  static func tap(_ k: Combo) {
    send(k, down: true)
    send(k, down: false)
  }
  static func perform(_ s: SystemAction) {
    if let key = s.media {
      for down in [true, false] {
        let value = down ? 0xa00 : 0xb00
        NSEvent.otherEvent(
          with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(value)),
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
          subtype: 8, data1: (key << 16) | value, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
      }
    } else if s == .clearInput {
      EditableText.clear()
    } else if s == .context, let point = CGEvent(source: nil)?.location {
      contextClick(at: point) { $0.post(tap: .cghidEventTap) }
    } else if s == .desktop {
      tap(Combo(103, 0))
    } else if s == .mission {
      tap(Combo(126, Combo.ctrl))
    } else if s == .sleep {
      let p = Process()
      p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
      p.arguments = ["displaysleepnow"]
      try? p.run()
    }
  }
}
