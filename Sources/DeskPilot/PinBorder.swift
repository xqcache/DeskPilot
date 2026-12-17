import AppKit

// The rim extends six points into the picture to keep every edge easy to grab.
struct PinBorder: OptionSet {
  let rawValue: Int
  static let left = Self(rawValue: 1), right = Self(rawValue: 2)
  static let bottom = Self(rawValue: 4), top = Self(rawValue: 8)
  static let width: CGFloat = 6
  static func hit(_ p: CGPoint, in rect: CGRect) -> Self {
    var edge = Self()
    if p.x <= rect.minX + width { edge.insert(.left) }
    if p.x >= rect.maxX - width { edge.insert(.right) }
    if p.y <= rect.minY + width { edge.insert(.bottom) }
    if p.y >= rect.maxY - width { edge.insert(.top) }
    return edge
  }
  // Cursor feedback and mouseDown must agree, even mid-animation or when
  // the title bar has flipped to the bottom of the window.
  static func hit(_ point: CGPoint, in picture: CGRect, chrome: PinFrame) -> Self {
    var edge = hit(point, in: picture)
    if point.y > picture.maxY && point.y < chrome.bounds.maxY - width { edge.remove(.top) }
    if point.y < picture.minY && point.y > chrome.bounds.minY + width { edge.remove(.bottom) }
    return edge
  }
  var cursor: NSCursor {
    guard !isEmpty else { return .arrow }
    if #available(macOS 15, *) {
      let position: NSCursor.FrameResizePosition
      switch self {
      case .left: position = .left
      case .right: position = .right
      case .bottom: position = .bottom
      case .top: position = .top
      case [.left, .bottom]: position = .bottomLeft
      case [.right, .bottom]: position = .bottomRight
      case [.left, .top]: position = .topLeft
      case [.right, .top]: position = .topRight
      default: return .arrow
      }
      return .frameResize(position: position, directions: .all)
    }
    if intersection([.top, .bottom]).isEmpty { return .resizeLeftRight }
    if intersection([.left, .right]).isEmpty { return .resizeUpDown }
    return contains(.left) == contains(.top) ? Self.descending : Self.ascending
  }
  private static let ascending = diagonal("arrow.up.right.and.arrow.down.left")
  private static let descending = diagonal("arrow.up.left.and.arrow.down.right")
  private static func diagonal(_ symbol: String) -> NSCursor {
    guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) else {
      return .resizeLeftRight
    }
    return NSCursor(
      image: image, hotSpot: CGPoint(x: image.size.width / 2, y: image.size.height / 2))
  }

  func adjusting(_ rect: CGRect, by delta: CGPoint, minimum: CGSize) -> CGRect {
    var result = rect
    if contains(.left) {
      result.size.width = max(minimum.width, rect.width - delta.x)
      result.origin.x = rect.maxX - result.width
    } else if contains(.right) {
      result.size.width = max(minimum.width, rect.width + delta.x)
    }
    if contains(.bottom) {
      result.size.height = max(minimum.height, rect.height - delta.y)
      result.origin.y = rect.maxY - result.height
    } else if contains(.top) {
      result.size.height = max(minimum.height, rect.height + delta.y)
    }
    return result
  }
}

final class PinnedSurface: NSView {
  let video = CALayer()
  private let surround = CAShapeLayer()
  private let label = NSTextField(labelWithString: "")
  private(set) var lights = [NSButton]()
  let pin = NSButton()
  private var anchor: (frame: CGRect, point: CGPoint, edge: PinBorder)?
  var frameRequested: ((CGRect, PinBorder) -> Void)?
  var controlPressed: ((NSWindow.ButtonType) -> Void)?
  private var tracking: NSTrackingArea?
  private var delay: DispatchWorkItem?
  private var link: CADisplayLink?
  private var start: CFTimeInterval = 0
  private var from: CGFloat = 0
  private var duration: Double = 0
  private(set) var expanded = false
  private(set) var phase: CGFloat = 0
  private(set) var chrome = PinFrame(
    picture: CGRect(x: 6, y: 44, width: 300, height: 200), phase: 0, below: false)
  private var below = false
  private var corners = PinCorners()
  func updateCorners(_ value: PinCorners) {
    corners = value
    render()
  }
  var dragging: Bool { anchor != nil }
  var picture: CGRect { PinFrame.picture(bounds) }
  var pointerChanged: ((CGPoint) -> Void)?
  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  private static let lightFill = NSColor(srgbRed: 0.95, green: 0.97, blue: 1, alpha: 1).cgColor
  private static let darkFill = NSColor(srgbRed: 0.17, green: 0.19, blue: 0.24, alpha: 1).cgColor
  var frameFill: CGColor {
    effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? Self.darkFill : Self.lightFill
  }
  func install(title: String) {
    wantsLayer = true
    surround.fillRule = .evenOdd
    surround.lineJoin = .round
    surround.lineWidth = 2
    video.isOpaque = false
    layer?.addSublayer(surround)
    video.contentsGravity = .resize
    layer?.addSublayer(video)
    label.stringValue = title
    label.font = .systemFont(ofSize: 13, weight: .semibold)
    label.lineBreakMode = .byTruncatingMiddle
    label.alignment = .center
    label.textColor = .labelColor
    addSubview(label)
    let mask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
    let names = ["关闭原窗口", "最小化原窗口", "最大化或还原原窗口"]
    for (index, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
      .enumerated()
    {
      guard let button = NSWindow.standardWindowButton(kind, for: mask) else { continue }
      button.toolTip = names[index]
      button.setAccessibilityLabel(names[index])
      button.tag = index
      button.target = self
      button.action = #selector(control(_:))
      button.isEnabled = true
      lights.append(button)
      addSubview(button)
    }
    pin.isBordered = false
    pin.title = ""
    pin.imagePosition = .imageOnly
    pin.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "取消置顶")?
      .withSymbolConfiguration(.init(pointSize: 14, weight: .semibold))
    pin.contentTintColor = .systemBlue
    pin.toolTip = "取消置顶"
    pin.setAccessibilityLabel("取消置顶")
    pin.target = self
    pin.action = #selector(unpin)
    addSubview(pin)
    render()
  }
  @objc private func unpin() { window?.close() }
  @objc private func control(_ sender: NSButton) {
    switch sender.tag {
    case 0: controlPressed?(.closeButton)
    case 1: controlPressed?(.miniaturizeButton)
    case 2: controlPressed?(.zoomButton)
    default: break
    }
  }
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    if wantsLayer { render() }
  }
  override func layout() {
    super.layout()
    updatePlacement()
    render()
  }
  func updatePlacement() {
    guard !dragging, let window, let screen = window.screen else { return }
    let next = PinFrame.below(PinFrame.picture(window.frame), visible: screen.visibleFrame)
    if next != below {
      below = next
      render()
    }
  }
  private func render() {
    let rect = picture
    guard rect.width >= 40, rect.height >= 40 else { return }
    chrome = PinFrame(picture: rect, phase: phase, below: below, corners: corners)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    surround.frame = bounds
    surround.contentsScale = window?.backingScaleFactor ?? 1
    surround.path = chrome.material
    let fill = frameFill
    if surround.fillColor != fill {
      surround.fillColor = fill
      surround.strokeColor = fill
    }
    video.frame = rect
    let center = chrome.pinCenter
    pin.frame = CGRect(x: center.x - 13, y: center.y - 12, width: 26, height: 24).integral
    let alpha = chrome.controls
    let y = chrome.headerY
    for b in lights {
      b.isEnabled = true
      b.alphaValue = alpha
      b.isHidden = alpha < 0.02 || (rect.width < 102 && b.tag > 0)
      b.frame =
        CGRect(x: rect.minX + 10 + CGFloat(b.tag) * 19, y: y - 7, width: 14, height: 14).integral
    }
    label.alphaValue = alpha
    label.isHidden = alpha < 0.02 || rect.width < 190
    label.frame =
      CGRect(x: rect.minX + 72, y: y - 9, width: max(0, rect.width - 144), height: 18).integral
    if link == nil {
      window?.invalidateShadow()
    }
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(
      rect: .zero,
      options: [
        .activeAlways, .inVisibleRect, .cursorUpdate, .mouseMoved, .mouseEnteredAndExited,
        .enabledDuringMouseDrag,
      ], owner: self, userInfo: nil)
    tracking = area
    addTrackingArea(area)
  }
  private func track(_ event: NSEvent) {
    guard let window else { return }
    pointerChanged?(window.convertPoint(toScreen: event.locationInWindow))
    if event.type == .mouseExited && !dragging {
      NSCursor.arrow.set()
      return
    }
    if !window.ignoresMouseEvents {
      let edge = anchor?.edge ?? PinBorder.hit(event.locationInWindow, in: picture, chrome: chrome)
      edge.cursor.set()
    }
  }
  override func cursorUpdate(with event: NSEvent) { track(event) }
  override func mouseMoved(with event: NSEvent) { track(event) }
  override func mouseEntered(with event: NSEvent) { track(event) }
  override func mouseExited(with event: NSEvent) { track(event) }
  func hover(_ inside: Bool) {
    if inside || dragging {
      delay?.cancel()
      delay = nil
      transition(true)
    } else if expanded && delay == nil {
      let wait = DispatchWorkItem { [weak self] in
        guard let self else { return }
        self.delay = nil
        if !self.dragging { self.transition(false) }
      }
      delay = wait
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.10, execute: wait)
    }
  }
  private func transition(_ open: Bool) {
    guard expanded != open else { return }
    expanded = open
    from = phase
    start = CACurrentMediaTime()
    let target: CGFloat = open ? 1 : 0
    duration = (open ? 0.34 : 0.22) * max(0.35, min(1, Double(abs(target - from))))
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || abs(target - from) < 0.001 {
      stopLink()
      phase = target
      render()
      return
    }
    if link == nil {
      let clock = displayLink(target: self, selector: #selector(step(_:)))
      link = clock
      clock.add(to: .main, forMode: .common)
    }
  }
  @objc private func step(_ sender: CADisplayLink) {
    let elapsed = (CACurrentMediaTime() - start) / duration
    let value = PinFrame.progress(elapsed, opening: expanded)
    let target: CGFloat = expanded ? 1 : 0
    phase = from + (target - from) * value
    if elapsed >= 1 {
      phase = target
      stopLink()
    }
    render()
  }
  private func stopLink() {
    link?.invalidate()
    link = nil
  }
  func stop() {
    stopLink()
    delay?.cancel()
    delay = nil
    frameRequested = nil
    controlPressed = nil
    pointerChanged = nil
    anchor = nil
  }
  override func hitTest(_ point: NSPoint) -> NSView? {
    guard let v = super.hitTest(point) else { return nil }
    return v === label ? self : v
  }
  override func mouseDown(with event: NSEvent) {
    guard let window else { return }
    let point = event.locationInWindow
    let edge = PinBorder.hit(point, in: picture, chrome: chrome)
    edge.cursor.set()
    if event.clickCount == 2 && edge.isEmpty {
      unpin()
      return
    }
    anchor = (window.frame, window.convertPoint(toScreen: point), edge)
    hover(true)
  }
  override func mouseDragged(with event: NSEvent) {
    guard let window, let anchor else { return }
    anchor.edge.cursor.set()
    let point = window.convertPoint(toScreen: event.locationInWindow)
    let delta = CGPoint(x: point.x - anchor.point.x, y: point.y - anchor.point.y)
    let frame =
      anchor.edge.isEmpty
      ? anchor.frame.offsetBy(dx: delta.x, dy: delta.y)
      : anchor.edge.adjusting(anchor.frame, by: delta, minimum: window.minSize)
    frameRequested?(PinFrame.picture(frame), anchor.edge)
  }
  override func mouseUp(with event: NSEvent) {
    anchor = nil
    updatePlacement()
    track(event)
  }
  override func menu(for event: NSEvent) -> NSMenu? {
    let menu = NSMenu()
    menu.addItem(withTitle: "取消置顶", action: #selector(unpin), keyEquivalent: "").target = self
    return menu
  }
}
