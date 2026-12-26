import AppKit
import CoreVideo
import QuartzCore

// Follow the window server's alpha instead of assuming that all four corners
// are circular or share a radius. Read just the corner strips on a size change.
struct PinCorners {
  // A phone may still animate the bezel after the surface reaches its final
  // size. Recheck on one subsequent complete frame without starting a timer.
  struct Sampling {
    private var size: CGSize = .zero
    private var recheck: TimeInterval?

    mutating func needsMeasurement(_ pixels: CGSize, phone: Bool, at now: TimeInterval) -> Bool {
      if pixels != size {
        size = pixels
        recheck = phone ? now + 0.35 : nil
        return true
      }
      guard let deadline = recheck, now >= deadline else { return false }
      recheck = nil
      return true
    }
  }

  struct Curve {
    // Distances from the corner, from the vertical side to the horizontal side.
    let points: [CGPoint]
    var width: CGFloat { points.last?.x ?? 0 }
    static let square = Curve(points: [.zero])
    // Fallback for an opaque or padded iPhone Mirroring surface. Its title
    // strip has smaller corners than the phone bezel at the opposite end.
    static func continuous(_ radius: CGFloat) -> Curve {
      let points = (0...32).map { i -> CGPoint in
        let angle = CGFloat(i) * .pi / 64
        let x = radius * (1 - pow(cos(angle), 0.8))
        let y = radius * (1 - pow(sin(angle), 0.8))
        return CGPoint(x: x, y: y)
      }
      return Curve(points: points)
    }

    static func trace(limit: Int, scale: CGFloat, alpha: (Int, Int) -> UInt8) -> Curve {
      guard limit > 1, alpha(0, 0) < 128 else { return .square }
      var points: [CGPoint] = []
      for y in 0..<limit {
        guard let x = (0..<limit).first(where: { alpha($0, y) >= 128 }) else { return .square }
        if x == 0 {
          points.append(CGPoint(x: 0, y: CGFloat(y) / scale))
          return Curve(points: points.reversed())
        }
        let a = CGFloat(alpha(x - 1, y))
        let b = CGFloat(alpha(x, y))
        let boundary = CGFloat(x) - 0.5 + (127.5 - a) / (b - a)
        let px = min(points.last?.x ?? .infinity, boundary / scale)
        if y == 0 { points.append(CGPoint(x: px, y: 0)) }
        points.append(CGPoint(x: px, y: (CGFloat(y) + 0.5) / scale))
      }
      // A non-window shape or translucent content extending past the scan.
      return .square
    }
  }
  var topLeft = Curve.square, topRight = Curve.square
  var bottomLeft = Curve.square, bottomRight = Curve.square

  func forPhone(size: CGSize) -> Self {
    let side = min(size.width, size.height)
    let header = Curve.continuous(min(28, side * 0.085))
    let bezel = Curve.continuous(side * 0.175)
    return Self(topLeft: topLeft.width < 4 ? header : topLeft,
                topRight: topRight.width < 4 ? header : topRight,
                bottomLeft: bottomLeft.width < 4 ? bezel : bottomLeft,
                bottomRight: bottomRight.width < 4 ? bezel : bottomRight)
  }

  static func measure(_ image: CVPixelBuffer, scale: CGFloat, phone: Bool = false) -> Self {
    guard scale > 0, CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA,
      CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess
    else { return Self() }
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    guard let pixels = CVPixelBufferGetBaseAddress(image)?.assumingMemoryBound(to: UInt8.self)
    else { return Self() }
    let w = CVPixelBufferGetWidth(image)
    let h = CVPixelBufferGetHeight(image)
    let stride = CVPixelBufferGetBytesPerRow(image)
    // A magnified iPhone bezel can extend beyond 96 pt on both axes.
    // Bound its scan by the source size, keeping the corners disjoint.
    let third = min(w, h) / 3
    let limit = phone ? third : min(Int(96 * scale), third)
    func corner(_ right: Bool, _ bottom: Bool) -> Curve {
      Curve.trace(limit: limit, scale: scale) { x, y in
        pixels[(bottom ? h - 1 - y : y) * stride + (right ? w - 1 - x : x) * 4 + 3]
      }
    }
    return Self(
      topLeft: corner(false, false), topRight: corner(true, false),
      bottomLeft: corner(false, true), bottomRight: corner(true, true))
  }
}

// A rotating source can publish a temporary square enclosing both orientations.
// Keep the last stable geometry until the captured surface catches up.
struct PinRotation {
  // A permanent inset or letterbox must not leave the pin hidden.
  struct Animation {
    private var began: TimeInterval?
    private var last: TimeInterval?
    func active(at now: TimeInterval) -> Bool {
      guard let began, let last else { return false }
      return now - last < 0.15 && now - began < 1.0
    }
    mutating func hold(unstable: Bool, at now: TimeInterval) -> Bool {
      if unstable {
        if last == nil || now - (last ?? now) >= 0.15 { began = now }
        last = now
      }
      return unstable && active(at: now)
    }
  }

  // The native rotation starts inside an unchanged window. Detect its
  // transparent margins before the window server publishes the new bounds.
  static func inTransition(_ image: CVPixelBuffer) -> Bool {
    guard CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA,
          CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess else { return false }
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(image)?.assumingMemoryBound(to: UInt8.self)
    else { return false }
    let w = CVPixelBufferGetWidth(image), h = CVPixelBufferGetHeight(image)
    let stride = CVPixelBufferGetBytesPerRow(image)
    let d = min(w, h) / 24
    var clear = 0
    for k in 1...3 {
      for (x, y) in [(d, h*k/4), (w-1-d, h*k/4), (w*k/4, d), (w*k/4, h-1-d)] {
        if base[y * stride + x * 4 + 3] < 64 { clear += 1 }
      }
    }
    return clear >= 4
  }

  // The near-square surface encloses both orientations. A slow animation
  // (or a stalled stream) does not make it a valid phone window.
  static func isEnvelope(_ size: CGSize) -> Bool {
    min(size.width, size.height) > max(size.width, size.height) * 0.76
  }

  // A normal drag or a small change around 1:1 should stay responsive.
  static func mayRotate(from current: CGSize, to next: CGSize) -> Bool {
    guard current != next else { return false }
    let flips = (current.width - current.height) * (next.width - next.height) < 0
    let short = min(current.width, current.height)
    let long = max(current.width, current.height)
    let expanded = min(next.width, next.height) >= max(short * 1.25, long * 0.8)
    return (flips && !isEnvelope(current) && !isEnvelope(next)) || (expanded && isEnvelope(next))
  }

  private(set) var candidate: CGSize?
  private var since: TimeInterval = 0
  mutating func ready(_ size: CGSize, current: CGSize, at now: TimeInterval, phone: Bool) -> Bool {
    let square = Self.isEnvelope(size)
    if size == current && !(phone && square) {
      candidate = nil
      return true
    }
    if candidate != size {
      candidate = size
      since = now
    }
    // Other apps can actually settle on a square (e.g. a video player).
    // Confirm it with a matching, unpadded capture before switching.
    if square && phone { return false }
    return now - since >= (square ? 0.85 : 0.10)
  }

  static func matches(_ pixels: CGSize, target: CGSize, scale: CGFloat) -> Bool {
    abs(pixels.width - target.width * scale) <= 1 && abs(pixels.height - target.height * scale) <= 1
  }

  static func centered(_ size: CGSize, around frame: CGRect, visible: CGRect) -> CGRect {
    let x = max(visible.minX, min(visible.maxX - size.width, frame.midX - size.width / 2))
    let y = max(visible.minY, min(visible.maxY - size.height, frame.midY - size.height / 2))
    return CGRect(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: size)
  }
}

// A constant transparent margin keeps both the capture rect and AX coordinates
// independent of hover, the spring overshoot and the available space above.
struct PinFrame {
  static let side: CGFloat = 6, end: CGFloat = 44
  static let full = CGRect(x: 0, y: 0, width: 1, height: 1)
  // ScreenCaptureKit can pad the right and bottom of an old IOSurface while
  // the window is changing aspect ratio. Only display the reported content.
  static func contentsRect(_ rect: CGRect?, pixels: CGSize, scale: CGFloat) -> CGRect {
    guard let rect, rect.width > 0, rect.height > 0, pixels.width > 0, pixels.height > 0, scale > 0
    else { return full }
    let factor =
      rect.maxX * scale > pixels.width + 1 || rect.maxY * scale > pixels.height + 1 ? 1 : scale
    let x = (rect.minX * factor).rounded()
    let y = (rect.minY * factor).rounded()
    let w = (rect.maxX * factor).rounded() - x
    let h = (rect.maxY * factor).rounded() - y
    // AppKit's layer samples the IOSurface from the lower-left.
    let unit = CGRect(
      x: x / pixels.width, y: (pixels.height - y - h) / pixels.height, width: w / pixels.width,
      height: h / pixels.height
    ).intersection(full)
    return unit.isEmpty ? full : unit
  }
  static func outer(_ frame: CGRect) -> CGRect { frame.insetBy(dx: -side, dy: -end) }
  static func picture(_ frame: CGRect) -> CGRect { frame.insetBy(dx: side, dy: end) }
  static func below(_ frame: CGRect, visible: CGRect) -> Bool {
    frame.maxY + end > visible.maxY && frame.minY - end >= visible.minY
  }
  static func progress(_ time: CGFloat, opening: Bool) -> CGFloat {
    let t = min(1, max(0, time))
    if t == 0 || t == 1 { return t }
    if opening {
      // Ease out past the final height by about 1.5 points, then settle.
      let u = t - 1
      return 1 + u * u * (2.19 * u + 1.19)
    }
    return t * t * (3 - 2 * t)
  }
  let outline: CGPath
  let material: CGPath
  let picturePath: CGPath
  let gripBounds: CGRect
  let grips: [(CGRect, PinBorder)]
  let pinCenter: CGPoint
  var pinRect: CGRect {
    CGRect(x: pinCenter.x - 13, y: pinCenter.y - 12, width: 26, height: 24).integral
  }
  let headerY: CGFloat
  let controls: CGFloat
  let bounds: CGRect
  let below: Bool
  init(picture r: CGRect, phase: CGFloat, below: Bool, corners: PinCorners = PinCorners()) {
    self.below = below
    let t = min(1, max(0, phase))
    let left = r.minX
    let right = r.maxX
    let height = 27 + 13 * t + max(0, phase - 1) * 30
    let peak = r.maxY + height
    let shoulder = r.maxY + height * t * t
    let tl = below ? corners.bottomLeft : corners.topLeft
    let tr = below ? corners.bottomRight : corners.topRight
    let bl = below ? corners.topLeft : corners.bottomLeft
    let br = below ? corners.topRight : corners.bottomRight
    // Keep the small pin tab clear of the source's large continuous corners.
    let cap = tr.width > 16 ? PinCorners.Curve.continuous(16) : tr
    let base = left + tl.width
    let tab = max(base, right - 52)
    let start = tab + (base - tab) * t
    let end = min(right - cap.width, start + 22 - 10 * t)
    var path = CGMutablePath()
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: below ? 2 * r.midY - y : y) }
    func corner(_ curve: PinCorners.Curve, rightSide: Bool, top: Bool, y: CGFloat) {
      let forward = rightSide == top
      for i in curve.points.indices {
        let point = curve.points[forward ? i : curve.points.count - 1 - i]
        let next = p(rightSide ? right - point.x : left + point.x, top ? y - point.y : y + point.y)
        if i == 0 && !top && !rightSide { path.move(to: next) } else { path.addLine(to: next) }
      }
    }
    corner(bl, rightSide: false, top: false, y: r.minY)
    corner(br, rightSide: true, top: false, y: r.minY)
    corner(cap, rightSide: true, top: true, y: peak)
    path.addLine(to: p(end, peak))
    path.addCurve(
      to: p(start, shoulder), control1: p(start + (end - start) * 0.32, peak),
      control2: p(start + (end - start) * 0.68, shoulder))
    corner(tl, rightSide: false, top: true, y: shoulder)
    path.closeSubpath()
    outline = path.copy()!
    bounds = path.boundingBoxOfPath
    // The little pin tab is not a full-width title bar.
    gripBounds = t < 0.78 ? r : bounds
    // The expanding header moves one edge away from the pointer. Keep its
    // original hit surface too, before the new side strips at the corners.
    let seam: PinBorder = below ? .bottom : .top
    let original = gripBounds == r ? [] : PinBorder.grips(r).filter { $0.1.contains(seam) }
    grips = original + PinBorder.grips(gripBounds)
    path = CGMutablePath()
    // The even-odd cutout leaves the source itself completely unbacked.
    corner(bl, rightSide: false, top: false, y: r.minY)
    corner(br, rightSide: true, top: false, y: r.minY)
    corner(tr, rightSide: true, top: true, y: r.maxY)
    corner(tl, rightSide: false, top: true, y: r.maxY)
    path.closeSubpath()
    picturePath = path.copy()!
    path.addPath(outline)
    material = path
    headerY = p(0, r.maxY + height * 0.5).y
    pinCenter = p(r.maxX - 19 - 11 * t, r.maxY + height * 0.5 + 1 - t)
    let fade = max(0, (t - 0.78) / 0.22)
    controls = fade * fade * (3 - 2 * fade)
  }
}

// Borderless panels otherwise get forcibly constrained to the visible screen
// even when it is just the transparent animation margin crossing a display edge.
final class PinPanel: NSPanel {
  // DeskPilot settings may force their own theme. A floating frame belongs
  // to the desktop and must continue following system appearance changes.
  func followSystemAppearance() {
    applySystemAppearance()
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(systemAppearanceChanged(_:)),
      name: NSNotification.Name("AppleInterfaceThemeChangedNotification"), object: nil)
  }
  @objc private func systemAppearanceChanged(_ notification: Notification) {
    DispatchQueue.main.async { [weak self] in self?.applySystemAppearance() }
  }
  private func applySystemAppearance() {
    let dark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
  }
  deinit { DistributedNotificationCenter.default().removeObserver(self) }

  var routeMouse: ((NSEvent) -> Bool)?
  override func sendEvent(_ event: NSEvent) {
    if routeMouse?(event) != true { super.sendEvent(event) }
  }

  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
  override func performClose(_ sender: Any?) { close() }
}
