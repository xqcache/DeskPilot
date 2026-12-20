import AppKit
import CoreVideo
import QuartzCore

// Follow the window server's alpha instead of assuming that all four corners
// are circular or share a radius. Read just the corner strips on a size change.
struct PinCorners {
  struct Curve {
    // Distances from the corner, from the vertical side to the horizontal side.
    let points: [CGPoint]
    var width: CGFloat { points.last?.x ?? 0 }
    static let square = Curve(points: [.zero])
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

  static func measure(_ image: CVPixelBuffer, scale: CGFloat) -> Self {
    guard scale > 0, CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA,
      CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess
    else { return Self() }
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    guard let pixels = CVPixelBufferGetBaseAddress(image)?.assumingMemoryBound(to: UInt8.self)
    else { return Self() }
    let w = CVPixelBufferGetWidth(image)
    let h = CVPixelBufferGetHeight(image)
    let stride = CVPixelBufferGetBytesPerRow(image)
    let limit = min(Int(32 * scale), w / 3, h / 3)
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
  let pinCenter: CGPoint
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
    let base = left + tl.width
    let tab = max(base, right - 52)
    let start = tab + (base - tab) * t
    let end = min(right - tr.width, start + 22 - 10 * t)
    let path = CGMutablePath()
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
    corner(tr, rightSide: true, top: true, y: peak)
    path.addLine(to: p(end, peak))
    path.addCurve(
      to: p(start, shoulder), control1: p(start + (end - start) * 0.32, peak),
      control2: p(start + (end - start) * 0.68, shoulder))
    corner(tl, rightSide: false, top: true, y: shoulder)
    path.closeSubpath()
    outline = path.copy()!
    bounds = path.boundingBoxOfPath
    // The even-odd cutout leaves the source itself completely unbacked.
    corner(bl, rightSide: false, top: false, y: r.minY)
    corner(br, rightSide: true, top: false, y: r.minY)
    corner(tr, rightSide: true, top: true, y: r.maxY)
    corner(tl, rightSide: false, top: true, y: r.maxY)
    path.closeSubpath()
    material = path
    headerY = p(0, r.maxY + height * 0.5).y
    pinCenter = p(r.maxX - 19 + 2 * t, r.maxY + height * 0.5 + 1 - t)
    let fade = max(0, (t - 0.78) / 0.22)
    controls = fade * fade * (3 - 2 * fade)
  }
}

// Borderless panels otherwise get forcibly constrained to the visible screen
// even when it is just the transparent animation margin crossing a display edge.
final class PinPanel: NSPanel {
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
