import AppKit

// Frames are in AppKit screen points. The panel never takes a screenshot.
struct PickTarget: Equatable {
  let source: CGWindowID
  let pid: pid_t
  let frame: CGRect
  let unpin: Bool

  // Focus animations can change the bounds by a few points between events.
  func matches(_ other: PickTarget?) -> Bool {
    guard let other else { return false }
    return source == other.source && pid == other.pid && unpin == other.unpin
  }

  static func hit(
    _ point: CGPoint, in rows: [[String: Any]], desktopTop: CGFloat,
    mirrors: [CGWindowID: CGWindowID], pinned: Set<CGWindowID>, hitID: CGWindowID?
  ) -> PickTarget? {
    // AppKit sees through system and dimming overlays. In pick mode only, a
    // click-through mirror in front of that hit should also be removable.
    for row in rows {
      guard let id = (row[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
        id == hitID || mirrors[id] != nil,
        let pid = row[kCGWindowOwnerPID as String] as? pid_t,
        let layer = row[kCGWindowLayer as String] as? Int, layer >= 0,
        (row[kCGWindowAlpha as String] as? Double ?? 1) > 0,
        let bounds = row[kCGWindowBounds as String] as? NSDictionary,
        let cg = CGRect(dictionaryRepresentation: bounds)
      else { continue }
      let frame = CGRect(x: cg.minX, y: desktopTop - cg.maxY, width: cg.width, height: cg.height)
      guard frame.contains(point) else { continue }
      if pid == getpid(), let source = mirrors[id] {
        if let window = NSApp?.window(withWindowNumber: Int(id)),
          let view = window.contentView as? PinnedSurface
        {
          let local = window.convertPoint(fromScreen: point)
          guard view.chrome.outline.contains(local) || view.picture.contains(local) else {
            continue
          }
          return PickTarget(
            source: source, pid: pid, frame: window.convertToScreen(view.chrome.bounds), unpin: true
          )
        }
        return PickTarget(source: source, pid: pid, frame: frame, unpin: true)
      }
      guard layer == 0, pid != getpid(), frame.width > 40, frame.height > 40 else { return nil }
      return PickTarget(source: id, pid: pid, frame: frame, unpin: pinned.contains(id))
    }
    return nil
  }
}

final class PickPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  weak var picker: WindowPicker?
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 { picker?.cancel() }
  }
  override func cancelOperation(_ sender: Any?) { picker?.cancel() }
}

final class PickSurface: NSView {
  weak var picker: WindowPicker?
  var selection: PickTarget? { didSet { needsDisplay = true } }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [
          .activeAlways, .inVisibleRect, .mouseMoved,
          .mouseEnteredAndExited,
        ], owner: self))
  }
  override func mouseEntered(with event: NSEvent) { picker?.hover(NSEvent.mouseLocation) }
  override func mouseMoved(with event: NSEvent) { picker?.hover(NSEvent.mouseLocation) }
  override func mouseDown(with event: NSEvent) {
    if event.modifierFlags.contains(.control) {
      picker?.cancel()
      return
    }
    if let point = window?.convertPoint(toScreen: event.locationInWindow) { picker?.press(point) }
  }
  override func mouseUp(with event: NSEvent) {
    if let point = window?.convertPoint(toScreen: event.locationInWindow) { picker?.release(point) }
  }
  override func rightMouseDown(with event: NSEvent) { picker?.cancel() }
  override func draw(_ dirtyRect: NSRect) {
    guard let window else { return }
    let color: NSColor = selection?.unpin == true ? .systemOrange : .systemBlue
    let tint = NSColor.black.withAlphaComponent(0.09)
    tint.setFill()
    bounds.fill(using: .copy)
    if let selection {
      let frame = window.convertFromScreen(selection.frame)
      let path = NSBezierPath(roundedRect: frame.insetBy(dx: 2, dy: 2), xRadius: 10, yRadius: 10)
      color.withAlphaComponent(0.11).setFill()
      path.fill()
      color.setStroke()
      path.lineWidth = 4
      path.stroke()
    }
    let title = selection.map { $0.unpin ? L("点击取消置顶") : L("点击置顶") } ?? L("选择要置顶的窗口")
    let hint = NSAttributedString(
      string: title + L("    ·    Esc 或右键取消"),
      attributes: [
        .font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: NSColor.white,
      ])
    let size = hint.size()
    let pill = NSRect(
      x: bounds.midX - size.width / 2 - 18, y: bounds.maxY - 85,
      width: size.width + 36, height: 38)
    NSColor.black.withAlphaComponent(0.82).setFill()
    NSBezierPath(roundedRect: pill, xRadius: 19, yRadius: 19).fill()
    hint.draw(at: NSPoint(x: pill.minX + 18, y: pill.midY - size.height / 2))
  }
}

final class WindowPicker {
  typealias Hit = (CGPoint) -> PickTarget?
  private var panels: [PickPanel] = []
  private var resolve: Hit?
  private var finish: ((PickTarget?) -> Void)?
  private var timer: Timer?
  private var highlighted: PickTarget?
  private var pressed: PickTarget?
  private var spaceObserver: NSObjectProtocol?
  var active: Bool { finish != nil }

  func begin(
    mirrors: @escaping () -> [CGWindowID: CGWindowID], pinned: @escaping () -> Set<CGWindowID>,
    completion: @escaping (PickTarget?) -> Void
  ) {
    cancel()
    guard let desktopTop = NSScreen.screens.first?.frame.maxY else {
      completion(nil)
      return
    }
    panels = NSScreen.screens.map { screen in
      let panel = PickPanel(
        contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
      panel.picker = self
      panel.isOpaque = false
      panel.backgroundColor = .clear
      panel.hidesOnDeactivate = false
      panel.hasShadow = false
      panel.isReleasedWhenClosed = false
      panel.animationBehavior = .none
      panel.collectionBehavior = [.fullScreenAuxiliary, .stationary, .ignoresCycle]
      panel.level = .popUpMenu
      panel.acceptsMouseMovedEvents = true
      let view = PickSurface(frame: CGRect(origin: .zero, size: screen.frame.size))
      view.picker = self
      panel.contentView = view
      panel.setFrame(screen.frame, display: false)
      panel.orderFrontRegardless()
      return panel
    }

    // Use a snapshot for pointer movement, and recheck stacking on each click.
    var rows: [[String: Any]] = []
    let update = {
      rows =
        CGWindowListCopyWindowInfo(
          [.optionOnScreenOnly, .excludeDesktopElements],
          kCGNullWindowID) as? [[String: Any]] ?? []
    }
    update()
    refreshStack = update
    track(
      { [weak self] point in
        guard let panel = self?.panels.first(where: { $0.frame.contains(point) }) else {
          return nil
        }
        let hit = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: panel.windowNumber)
        return PickTarget.hit(
          point, in: rows, desktopTop: desktopTop, mirrors: mirrors(),
          pinned: pinned(), hitID: CGWindowID(exactly: hit))
      }, completion: completion)
    let current = panels.first { $0.frame.contains(NSEvent.mouseLocation) } ?? panels.first
    current?.makeKeyAndOrderFront(nil)
    hover(NSEvent.mouseLocation)
    DispatchQueue.main.async { [weak self] in
      guard let self, self.active else { return }
      self.refreshStack?()
      self.hover(NSEvent.mouseLocation)
    }
    spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.cancel() }
    timer = Timer.scheduledTimer(withTimeInterval: 45, repeats: false) { [weak self] _ in
      self?.cancel()
    }
  }

  private var refreshStack: (() -> Void)?
  func track(_ resolve: @escaping Hit, completion: @escaping (PickTarget?) -> Void) {
    self.resolve = resolve
    finish = completion
  }
  func hover(_ point: CGPoint) {
    let next = resolve?(point)
    guard highlighted != next else { return }
    highlighted = next
    for panel in panels { (panel.contentView as? PickSurface)?.selection = next }
  }
  func press(_ point: CGPoint) {
    let previous = highlighted
    refreshStack?()
    hover(point)
    pressed = previous?.matches(highlighted) == true ? highlighted : nil
  }
  func release(_ point: CGPoint) {
    refreshStack?()
    hover(point)
    defer { pressed = nil }
    guard let pressed, pressed.matches(highlighted) else { return }
    end(pressed)
  }
  func cancel() { end(nil) }
  private func end(_ target: PickTarget?) {
    let callback = finish
    finish = nil
    resolve = nil
    refreshStack = nil
    highlighted = nil
    pressed = nil
    timer?.invalidate()
    timer = nil
    if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
    spaceObserver = nil
    for panel in panels { panel.orderOut(nil) }
    panels.removeAll()
    callback?(target)
  }
}
