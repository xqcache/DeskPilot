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
// TISSelectInputSource may return before macOS has switched the active input source.
struct VoiceActivation {
  enum Decision { case wait, send, expired }
  let target: String?
  let deadline: TimeInterval
  func decision(current: String?, now: TimeInterval) -> Decision {
    if target == nil || current == target { return .send }
    return now < deadline ? .wait : .expired
  }
}

final class VoiceSession {
  let meter = VoiceMeter()
  private var audio: VoiceOutput?
  private var pressWork: DispatchWorkItem?
  var onSourceTimeout: () -> Void = {}
  private var previous: TISInputSource?, selected: String?
  private var shortcut = VoiceShortcut(send: InputEvents.send)
  private var hud: VoicePanel?
  private var finishWork: DispatchWorkItem?
  private var previewTimer: Timer?
  var active: Bool { audio != nil && finishWork == nil }
  func begin(_ p: RemotePreferences, monitor: Bool) throws {
    cancel()
    guard let device = LoopDevice.selected(p.microphone, in: LoopDevice.list()) else {
      throw Issue(L("请选择可用的虚拟麦克风。"))
    }
    let output = VoiceOutput()
    try output.start(device)
    audio = output
    meter.reset()
    if p.typing && !monitor {
      guard AXIsProcessTrusted() else {
        cancel()
        throw Issue(L("模拟语音快捷键需要辅助功能权限。"))
      }
      if p.switchIME {
        guard let target = VoiceSource.preferred(p.inputSource, in: VoiceSource.list()) else {
          cancel()
          throw Issue(L("请在系统设置中启用目标输入法，或关闭自动切换。"))
        }
        selected = target.id
        let old = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        if VoiceSource.value(old, kTISPropertyInputSourceID) != target.id {
          guard TISSelectInputSource(target.source) == noErr else {
            cancel()
            throw Issue(L("无法切换输入法。"))
          }
          previous = old
        }
      }
      let activation = VoiceActivation(
        target: selected, deadline: ProcessInfo.processInfo.systemUptime + 0.35)
      schedulePress(p.shortcut, activation, delay: 0.055)
    }
    if p.showVoiceOverlay { show(typing: p.typing) }
  }
  private func schedulePress(_ combo: Combo, _ activation: VoiceActivation, delay: TimeInterval) {
    let press = DispatchWorkItem { [weak self] in
      guard let self, self.active else { return }
      let current = activation.target.flatMap { _ in
        VoiceSource.value(
          TISCopyCurrentKeyboardInputSource().takeRetainedValue(), kTISPropertyInputSourceID)
      }
      switch activation.decision(current: current, now: ProcessInfo.processInfo.systemUptime) {
      case .send: self.shortcut.press(combo)
      case .wait: self.schedulePress(combo, activation, delay: 0.025)
      case .expired: self.onSourceTimeout()
      }
    }
    pressWork = press
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: press)
  }
  func play(_ samples: [Float]) -> Bool {
    guard active, let audio else { return false }
    meter.push(samples)
    return audio.play(samples)
  }
  func end() {
    guard active, let audio else { return }
    drain(until: ProcessInfo.processInfo.systemUptime + audio.drainTimeout)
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
