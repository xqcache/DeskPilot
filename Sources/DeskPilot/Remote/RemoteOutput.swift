import Carbon.HIToolbox
import SwiftUI

struct VoiceSource: Identifiable {
  let id: String, name: String
  let source: TISInputSource
  static func value(_ source: TISInputSource, _ key: CFString) -> String {
    guard let ptr = TISGetInputSourceProperty(source, key) else { return "" }
    return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
  }
  static func list() -> [Self] {
    let filter =
      [
        kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource!,
        kTISPropertyInputSourceIsSelectCapable: kCFBooleanTrue!,
      ] as CFDictionary
    guard
      let values = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource]
    else { return [] }
    return values.map {
      Self(
        id: value($0, kTISPropertyInputSourceID), name: value($0, kTISPropertyLocalizedName),
        source: $0)
    }
  }
  static func preferred(_ id: String, in sources: [Self]) -> Self? {
    sources.first {
      id.isEmpty ? $0.id.lowercased().contains("wetype") || $0.name.contains("微信") : $0.id == id
    }
  }
}
enum RemoteText {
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
    guard let field = FinderRename.child(app, kAXFocusedUIElementAttribute) else { return false }
    var writable = DarwinBoolean(false)
    guard
      AXUIElementIsAttributeSettable(field, kAXValueAttribute as CFString, &writable) == .success,
      accepts(
        role: FinderRename.role(field),
        subrole: FinderRename.value(field, kAXSubroleAttribute) as? String,
        enabled: FinderRename.value(field, kAXEnabledAttribute) as? Bool == true,
        writable: writable.boolValue),
      target.isActive, FinderRename.child(app, kAXFocusedUIElementAttribute) == field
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

enum RemoteEvents {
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
  static func perform(_ s: RemoteSystem) {
    if let key = s.media {
      for down in [true, false] {
        let value = down ? 0xa00 : 0xb00
        NSEvent.otherEvent(
          with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(value)),
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
          subtype: 8, data1: (key << 16) | value, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
      }
    } else if s == .clearInput {
      RemoteText.clear()
    } else if s == .context, let point = CGEvent(source: nil)?.location {
      for type in [CGEventType.rightMouseDown, .rightMouseUp] {
        CGEvent(
          mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .right)?
          .post(tap: .cghidEventTap)
      }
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
final class VoiceMeter: ObservableObject {
  @Published var bars = [CGFloat](repeating: 0, count: 29)
  @Published var seconds = 0
  private var last = 0.0, start = 0.0, peak: Float = 0
  func reset() {
    start = ProcessInfo.processInfo.systemUptime
    last = 0
    seconds = 0
    peak = 0
    bars = Array(repeating: 0, count: 29)
  }
  func push(_ samples: [Float]) {
    let now = ProcessInfo.processInfo.systemUptime
    for s in samples { peak = max(peak, abs(s)) }
    guard now - last >= 0.035 else { return }
    last = now
    seconds = Int(now - start)
    bars = Array(bars.dropFirst()) + [min(1, CGFloat(peak).squareRoot() * 1.55)]
    peak = 0
  }
}
struct VoiceWave: View {
  @ObservedObject var meter: VoiceMeter
  var body: some View {
    GeometryReader { geo in
      HStack(spacing: 0) {
        ForEach(0..<meter.bars.count, id: \.self) { i in
          Capsule().frame(
            width: geo.size.width / CGFloat(meter.bars.count) * 0.58,
            height: max(3, geo.size.height * meter.bars[i])
          ).frame(maxWidth: .infinity)
        }
      }.frame(height: geo.size.height).foregroundStyle(
        LinearGradient(colors: [.indigo, .cyan], startPoint: .leading, endPoint: .trailing))
    }
  }
}
private struct VoiceCapsule: View {
  @ObservedObject var meter: VoiceMeter
  var body: some View {
    HStack(spacing: 15) {
      Image(systemName: "mic.fill").font(.title3).padding(9).background(
        .indigo.gradient, in: Circle())
      VoiceWave(meter: meter).frame(width: 123, height: 34)
      Text(String(format: "%02d:%02d", meter.seconds / 60, meter.seconds % 60)).monospacedDigit()
    }.foregroundStyle(.white).padding(.horizontal, 15).frame(height: 58).background(
      Color(red: 0.13, green: 0.15, blue: 0.23).opacity(0.96), in: Capsule())
  }
}
// Keep the original shortcut until key-up, even if the user changes settings
// or the peripheral disappears. Multiple shutdown callbacks are harmless.
struct VoiceShortcut {
  let send: (Combo, Bool) -> Void
  private(set) var held: Combo?
  mutating func press(_ combo: Combo) {
    guard combo != held else { return }
    release()
    held = combo
    send(combo, true)
  }
  mutating func release() {
    guard let combo = held else { return }
    held = nil
    send(combo, false)
  }
}
final class VoiceSession {
  let meter = VoiceMeter()
  private var audio: VoiceOutput?
  private var pressWork: DispatchWorkItem?
  private var previous: TISInputSource?, selected: String?
  private var shortcut = VoiceShortcut(send: RemoteEvents.send)
  private var hud: VoicePanel?
  private var finishWork: DispatchWorkItem?
  private var previewTimer: Timer?
  var active: Bool { audio != nil && finishWork == nil }
  func begin(_ p: RemotePreferences, monitor: Bool) throws {
    cancel()
    guard let device = LoopDevice.selected(p.microphone, in: LoopDevice.list()) else {
      throw Issue("请选择可用的虚拟麦克风。")
    }
    let output = VoiceOutput()
    try output.start(device)
    audio = output
    meter.reset()
    if p.typing && !monitor {
      guard AXIsProcessTrusted() else {
        cancel()
        throw Issue("模拟语音快捷键需要辅助功能权限。")
      }
      if p.switchIME {
        guard let target = VoiceSource.preferred(p.inputSource, in: VoiceSource.list()) else {
          cancel()
          throw Issue("请在系统设置中启用目标输入法，或关闭自动切换。")
        }
        let old = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        if VoiceSource.value(old, kTISPropertyInputSourceID) != target.id {
          guard TISSelectInputSource(target.source) == noErr else {
            cancel()
            throw Issue("无法切换输入法。")
          }
          previous = old
          selected = target.id
        }
      }
      // Allow the remote’s native key and any input source switch to settle first.
      let press = DispatchWorkItem { [weak self] in
        guard let self, self.active else { return }
        self.shortcut.press(p.shortcut)
      }
      pressWork = press
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.055, execute: press)
    }
    if p.showVoiceOverlay { show(typing: p.typing) }
  }
  func play(_ samples: [Float]) -> Bool {
    guard active, let audio else { return false }
    meter.push(samples)
    return audio.play(samples)
  }
  func end() {
    guard active else { return }
    drain(until: ProcessInfo.processInfo.systemUptime + 0.32)
  }
  private func drain(until deadline: Double) {
    if ProcessInfo.processInfo.systemUptime >= deadline {
      cancel()
      return
    }
    if audio?.drained != false {
      // The loopback driver presents the final samples to readers 64 ms after playback.
      let item = DispatchWorkItem { [weak self] in self?.cancel() }
      finishWork = item
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.075, execute: item)
      return
    }
    let item = DispatchWorkItem { [weak self] in self?.drain(until: deadline) }
    finishWork = item
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.015, execute: item)
  }
  func cancel() {
    pressWork?.cancel()
    pressWork = nil
    finishWork?.cancel()
    finishWork = nil
    shortcut.release()
    if let previous, let selected,
      VoiceSource.value(
        TISCopyCurrentKeyboardInputSource().takeRetainedValue(), kTISPropertyInputSourceID)
        == selected
    {
      TISSelectInputSource(previous)
    }
    previous = nil
    selected = nil
    audio?.stop()
    audio = nil
    if let panel = hud {
      if panel.dragging { panel.savePosition() }
      hud = nil
      NSAnimationContext.runAnimationGroup(
        { ctx in
          ctx.duration = 0.16
          panel.animator().alphaValue = 0
        }, completionHandler: { panel.orderOut(nil) })
    }
    previewTimer?.invalidate()
    previewTimer = nil
  }
  func preview(typing: Bool) {
    guard audio == nil else { return }
    cancel()
    meter.reset()
    show(typing: typing)
    previewTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) {
      [weak self] timer in
      guard let self, self.meter.seconds < 8 || self.hud?.dragging == true else {
        timer.invalidate()
        self?.cancel()
        return
      }
      self.meter.push([Float.random(in: 0.003...0.38)])
    }
  }
  private func show(typing: Bool) {
    guard
      let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
        ?? NSScreen.main
    else { return }
    let view = NSHostingView(rootView: VoiceCapsule(meter: meter))
    let size = view.fittingSize
    let frame = NSRect(origin: .zero, size: size)
    let p = VoicePanel(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    p.isOpaque = false
    p.backgroundColor = .clear
    p.level = .statusBar
    p.hidesOnDeactivate = false
    p.isMovable = false
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    p.contentView = view
    p.place(on: screen, typing: typing)
    p.alphaValue = 0
    p.orderFrontRegardless()
    hud = p
    NSAnimationContext.runAnimationGroup { ctx in
      ctx.duration = 0.15
      p.animator().alphaValue = 1
    }
  }
}
