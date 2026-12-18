import AppKit

struct VoicePosition {
  let area: CGRect
  let size: CGSize
  private var travel: CGSize {
    CGSize(width: max(0, area.width - size.width), height: max(0, area.height - size.height))
  }
  func bounded(_ point: CGPoint) -> CGPoint {
    CGPoint(
      x: max(area.minX, min(point.x, area.minX + travel.width)),
      y: max(area.minY, min(point.y, area.minY + travel.height)))
  }
  func fractions(_ point: CGPoint) -> [Double] {
    let p = bounded(point)
    return [(p.x - area.minX) / max(1, travel.width), (p.y - area.minY) / max(1, travel.height)]
  }
  func origin(_ saved: [Double]?, typing: Bool) -> CGPoint {
    guard let saved, saved.count == 2, saved.allSatisfy({ $0.isFinite }) else {
      return bounded(CGPoint(x: area.midX - size.width / 2, y: area.minY + (typing ? 112 : 32)))
    }
    return bounded(
      CGPoint(x: area.minX + saved[0] * travel.width, y: area.minY + saved[1] * travel.height))
  }
}

// A non-activating panel preserves the insertion point in the target application.
final class VoicePanel: NSPanel {
  private static let key = "remoteVoicePanelPosition"
  private var offset: CGPoint?
  private var typing = false
  var dragging: Bool { offset != nil }
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
  func place(on screen: NSScreen, typing: Bool) {
    self.typing = typing
    restore(screen)
    NotificationCenter.default.addObserver(
      self, selector: #selector(relayout),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
  }
  private func restore(_ screen: NSScreen) {
    let layout = VoicePosition(area: screen.visibleFrame, size: frame.size)
    setFrameOrigin(
      layout.origin(UserDefaults.standard.array(forKey: Self.key) as? [Double], typing: typing))
  }
  @objc private func relayout() {
    if let target = screen ?? NSScreen.main { restore(target) }
  }
  override func sendEvent(_ event: NSEvent) {
    switch event.type {
    case .leftMouseDown:
      if event.clickCount == 2 {
        UserDefaults.standard.removeObject(forKey: Self.key)
        relayout()
      } else {
        offset = event.locationInWindow
      }
    case .leftMouseDragged:
      guard let offset else { return }
      let p = convertPoint(toScreen: event.locationInWindow)
      guard let target = NSScreen.screens.first(where: { $0.frame.contains(p) }) ?? screen else {
        return
      }
      let layout = VoicePosition(area: target.visibleFrame, size: frame.size)
      setFrameOrigin(layout.bounded(CGPoint(x: p.x - offset.x, y: p.y - offset.y)))
    case .leftMouseUp:
      if dragging { savePosition() }
      offset = nil
    default: super.sendEvent(event)
    }
  }
  func savePosition() {
    guard let screen else { return }
    let layout = VoicePosition(area: screen.visibleFrame, size: frame.size)
    UserDefaults.standard.set(layout.fractions(frame.origin), forKey: Self.key)
  }
}
