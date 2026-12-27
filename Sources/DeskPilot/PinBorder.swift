import AppKit

// A non-activating panel can receive mouse events while NSCursor.set() only
// updates this application's cursor. Opt in on our own WindowServer connection
// for the synchronous resize update only. Fall back to AppKit on other systems.
@MainActor private enum PinCursor {
  private typealias Connection = @convention(c) () -> Int32
  private typealias Property = @convention(c) (Int32, Int32, CFString, CFBoolean) -> Int32
  private static let connection = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSMainConnectionID")
    .map { unsafeBitCast($0, to: Connection.self) }
  private static let property = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSSetConnectionProperty")
    .map { unsafeBitCast($0, to: Property.self) }

  static func set(_ cursor: NSCursor) {
    guard !NSApp.isActive, let connection, let property else { cursor.set(); return }
    let id = connection()
    let key = "SetsCursorInBackground" as CFString
    guard property(id, id, key, kCFBooleanTrue) == 0 else { cursor.set(); return }
    defer { _ = property(id, id, key, kCFBooleanFalse) }
    cursor.set()
  }
}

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
  // WindowServer discards fully transparent pixels. Keep the same eight
  // regions for the backing layer, cursor rectangles and drag hit testing.
  static func grips(_ rect: CGRect) -> [(CGRect, Self)] {
    let reach = min(16, min(rect.width, rect.height) / 4)
    let outer = rect.insetBy(dx: -width, dy: -width)
    let w = reach + width
    return [
      (CGRect(x: outer.minX, y: outer.minY, width: w, height: w), [.bottom, .left]),
      (CGRect(x: outer.maxX - w, y: outer.minY, width: w, height: w), [.bottom, .right]),
      (CGRect(x: outer.minX, y: outer.maxY - w, width: w, height: w), [.top, .left]),
      (CGRect(x: outer.maxX - w, y: outer.maxY - w, width: w, height: w), [.top, .right]),
      (CGRect(x: outer.minX, y: rect.minY + reach, width: 2 * width, height: outer.height - 2 * w), .left),
      (CGRect(x: outer.maxX - 2 * width, y: rect.minY + reach, width: 2 * width, height: outer.height - 2 * w), .right),
      (CGRect(x: rect.minX + reach, y: outer.minY, width: outer.width - 2 * w, height: 2 * width), .bottom),
      (CGRect(x: rect.minX + reach, y: outer.maxY - 2 * width, width: outer.width - 2 * w, height: 2 * width), .top),
    ]
  }

  static func hit(_ point: CGPoint, in picture: CGRect, chrome: PinFrame) -> Self {
    let bounds = chrome.gripBounds
    guard bounds.insetBy(dx: -width, dy: -width).contains(point) else { return [] }
    if chrome.pinRect.contains(point) && !picture.contains(point) { return [] }
    if let grip = chrome.grips.first(where: { $0.0.contains(point) }) { return grip.1 }
    // Keep a corner reachable when the header moves away from the pointer.
    if picture.contains(point) {
      let edge = hit(point, in: picture)
      if !edge.isEmpty { return edge }
    }
    // The bezel of a large phone can have a radius over 60 points.
    let dx = min(point.x - bounds.minX, bounds.maxX - point.x)
    let dy = min(point.y - bounds.minY, bounds.maxY - point.y)
    if max(dx, dy) <= 32, abs(dx - dy) <= 12 {
      let left = point.x < bounds.midX
      let bottom = point.y < bounds.midY
      let test = CGPoint(x: point.x + (left ? -width : width), y: point.y + (bottom ? -width : width))
      if !chrome.outline.contains(test) {
        return [left ? .left : .right, bottom ? .bottom : .top]
      }
    }
    return []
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

// A nonactivating panel is never key, so AppKit's standard traffic lights
// remain inactive even while the mouse is directly over their hit targets.
final class PinLight: NSButton {
  var showingSymbol = false {
    didSet { if oldValue != showingSymbol { needsDisplay = true } }
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func draw(_ dirtyRect: NSRect) {
    let active = showingSymbol || isHighlighted
    let colors: [NSColor] = [.systemRed, .systemYellow, .systemGreen]
    let fill = active ? colors[tag] : NSColor.tertiaryLabelColor
    let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.75, dy: 0.75))
    (isHighlighted ? fill.blended(withFraction: 0.22, of: .black) ?? fill : fill).setFill()
    circle.fill()
    NSColor.black.withAlphaComponent(0.18).setStroke()
    circle.lineWidth = 0.5
    circle.stroke()
    guard active else { return }
    let path = NSBezierPath()
    let x = bounds.midX, y = bounds.midY
    if tag == 0 {
      path.move(to: CGPoint(x: x - 2.4, y: y - 2.4))
      path.line(to: CGPoint(x: x + 2.4, y: y + 2.4))
      path.move(to: CGPoint(x: x - 2.4, y: y + 2.4))
      path.line(to: CGPoint(x: x + 2.4, y: y - 2.4))
    } else {
      path.move(to: CGPoint(x: x - 3, y: y))
      path.line(to: CGPoint(x: x + 3, y: y))
      if tag == 2 {
        path.move(to: CGPoint(x: x, y: y - 3))
        path.line(to: CGPoint(x: x, y: y + 3))
      }
    }
    path.lineWidth = 1.3
    path.lineCapStyle = .round
    NSColor.black.withAlphaComponent(0.65).setStroke()
    path.stroke()
  }
}

final class PinnedSurface: NSView {
  let video = CALayer()
  private let surround = CAShapeLayer()
  private let gripLayer = CAShapeLayer()
  private let label = NSTextField(labelWithString: "")
  private(set) var lights = [PinLight]()
  private var pointer: CGPoint?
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
  private let phoneMask = CAShapeLayer()
  private var phone = false
  private var maskSize = CGSize.zero
  private var lastCursorBounds = CGRect.zero
  private var resizingCursor = false
  func updateCorners(_ value: PinCorners) {
    maskSize = .zero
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
  func install(title: String, phone: Bool = false) {
    self.phone = phone
    if phone { video.mask = phoneMask }
    wantsLayer = true
    surround.fillRule = .evenOdd
    surround.lineJoin = .round
    surround.lineWidth = 2
    video.isOpaque = false
    gripLayer.fillColor = CGColor(gray: 0.5, alpha: 0.016)
    layer?.addSublayer(gripLayer)
    layer?.addSublayer(surround)
    video.contentsGravity = .resize
    layer?.addSublayer(video)
    label.stringValue = title
    label.font = .systemFont(ofSize: 13, weight: .semibold)
    label.lineBreakMode = .byTruncatingMiddle
    label.alignment = .center
    label.textColor = .labelColor
    addSubview(label)
    let names = [L("关闭原窗口"), L("最小化原窗口"), L("最大化或还原原窗口")]
    for (index, name) in names.enumerated() {
      let button = PinLight()
      button.isBordered = false
      button.title = ""
      button.toolTip = name
      button.setAccessibilityLabel(name)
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
    pin.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: L("取消置顶"))?
      .withSymbolConfiguration(.init(pointSize: 14, weight: .semibold))
    pin.image?.isTemplate = true
    pin.contentTintColor = .systemBlue
    pin.toolTip = L("取消置顶")
    pin.setAccessibilityLabel(L("取消置顶"))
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
    let shape = phone ? corners.forPhone(size: rect.size) : corners
    chrome = PinFrame(picture: rect, phase: phase, below: below, corners: shape)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    if lastCursorBounds != chrome.gripBounds {
      lastCursorBounds = chrome.gripBounds
      gripLayer.frame = bounds
      let path = CGMutablePath()
      for (region, _) in chrome.grips { path.addRect(region) }
      gripLayer.path = path
      window?.invalidateCursorRects(for: self)
    }
    surround.frame = bounds
    surround.contentsScale = window?.backingScaleFactor ?? 1
    surround.path = chrome.material
    let fill = frameFill
    if surround.fillColor != fill {
      pin.contentTintColor = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.39, green: 0.75, blue: 1, alpha: 1)
        : NSColor(srgbRed: 0.02, green: 0.39, blue: 0.91, alpha: 1)
      surround.fillColor = fill
      surround.strokeColor = fill
    }
    video.frame = rect
    if phone && maskSize != rect.size {
      maskSize = rect.size
      phoneMask.frame = video.bounds
      var shift = CGAffineTransform(translationX: -rect.minX, y: -rect.minY)
      phoneMask.path = chrome.picturePath.copy(using: &shift)
    }
    pin.frame = chrome.pinRect
    let alpha = chrome.controls
    let y = chrome.headerY
    for b in lights {
      b.isEnabled = true
      b.alphaValue = alpha
      b.isHidden = alpha < 0.02 || (rect.width < 102 && b.tag > 0)
      b.frame =
        CGRect(x: rect.minX + 10 + CGFloat(b.tag) * 19, y: y - 7, width: 14, height: 14).integral
    }
    updateLights(at: pointer)
    label.alphaValue = alpha
    label.isHidden = alpha < 0.02 || rect.width < 190
    label.frame =
      CGRect(x: rect.minX + 72, y: y - 9, width: max(0, rect.width - 144), height: 18).integral
    if link == nil {
      window?.invalidateShadow()
    }
  }

  func updateLights(at point: CGPoint?) {
    pointer = point
    let over = point.map { p in
      lights.contains { !$0.isHidden && $0.frame.insetBy(dx: -2.5, dy: -3).contains(p) }
    } ?? false
    for light in lights where light.showingSymbol != over { light.showingSymbol = over }
  }

  override func resetCursorRects() {
    super.resetCursorRects()
    for (region, edge) in chrome.grips.reversed() {
      addCursorRect(region.intersection(bounds), cursor: edge.cursor)
    }
  }

  // The panel misses mouseMoved when it is passing input to the original.
  // Refresh on handoff too, without overriding the source's text/link cursor.
  @discardableResult func updateCursor(at point: CGPoint, ownsPointer: Bool) -> Bool {
    let edge = anchor?.edge ?? PinBorder.hit(point, in: picture, chrome: chrome)
    if ownsPointer && !edge.isEmpty {
      PinCursor.set(edge.cursor)
      resizingCursor = true
    } else if resizingCursor {
      PinCursor.set(.arrow)
      resizingCursor = false
    }
    return resizingCursor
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
    updateCursor(at: event.locationInWindow, ownsPointer: dragging ||
      (!window.ignoresMouseEvents && event.type != .mouseExited && bounds.contains(event.locationInWindow)))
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
    updateCursor(at: .zero, ownsPointer: false)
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
    if edge.isEmpty && (picture.contains(point) || !chrome.outline.contains(point)) {
      pointerChanged?(window.convertPoint(toScreen: point))
      return
    }
    updateCursor(at: point, ownsPointer: true)
    if event.clickCount == 2 && edge.isEmpty {
      unpin()
      return
    }
    anchor = (window.frame, window.convertPoint(toScreen: point), edge)
    hover(true)
  }
  override func mouseDragged(with event: NSEvent) {
    guard let window, let anchor else { return }
    if !anchor.edge.isEmpty { PinCursor.set(anchor.edge.cursor) }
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
    if picture.contains(event.locationInWindow) { return nil }
    let menu = NSMenu()
    menu.addItem(withTitle: L("取消置顶"), action: #selector(unpin), keyEquivalent: "").target = self
    return menu
  }
}
