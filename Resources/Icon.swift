import AppKit

@main
enum IconRenderer {
  static func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
      srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: alpha)
  }

  static func tile(_ width: CGFloat, _ height: CGFloat, _ y: CGFloat, _ radius: CGFloat)
    -> NSBezierPath
  {
    NSBezierPath(
      roundedRect: NSRect(x: 512 - width / 2, y: y, width: width, height: height),
      xRadius: radius, yRadius: radius)
  }

  static func paint(_ path: NSBezierPath, _ colors: [Int], angle: CGFloat = -90) {
    NSGradient(colors: colors.map { color($0) })!.draw(in: path, angle: angle)
  }

  static func rim(_ path: NSBezierPath, _ width: CGFloat, _ rgb: Int, _ alpha: CGFloat = 1) {
    color(rgb, alpha).setStroke()
    path.lineWidth = width
    path.stroke()
  }

  static func shadow(_ path: NSBezierPath, _ distance: CGFloat, _ blur: CGFloat, _ opacity: CGFloat)
  {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color(0x001439, opacity)
    shadow.shadowOffset = NSSize(width: 0, height: -distance)
    shadow.shadowBlurRadius = blur
    shadow.set()
    color(0x11265A).setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()
  }

  static func draw(pixels: Int) {
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
    let base = tile(824, 824, 100, 188)
    shadow(base, 15 * scale, 24 * scale, 0.3)
    paint(base, [0x49DBFF, 0x137BFA, 0x3047DF, 0x252391], angle: -67)
    rim(base, 4, 0x173EAC, 0.35)
    rim(tile(812, 812, 106, 182), 6, 0xE6FAFF, 0.38)
    let dial = DeskMark.outline()
    shadow(dial, 16 * scale, 20 * scale, 0.36)
    paint(dial, [0xFFFFFF, 0xFAFDFF, 0xC3E2FF], angle: -70)
    rim(dial, 3, 0xFFFFFF, 0.65)
    let bar = DeskMark.slider()
    shadow(bar, 9 * scale, 14 * scale, 0.3)
    paint(bar, [0xADFFF6, 0x31E8D9, 0x00BDCB])
    let knob = DeskMark.knob()
    shadow(knob, 9 * scale, 14 * scale, 0.36)
    paint(knob, [0xDCFFF8, 0x51FFDA, 0x05D0CB], angle: -60)
    rim(knob, 3, 0xCEFFFA, 0.72)
  }

  static func main() throws {
    guard CommandLine.arguments.count == 2 else { throw CocoaError(.fileWriteInvalidFileName) }
    let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    for points in [16, 32, 128, 256, 512] {
      for scale in [1, 2] {
        let n = points * scale
        let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
          bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(pixels: n)
        NSGraphicsContext.current = nil
        let suffix = scale == 1 ? "" : "@2x"
        let url = directory.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
        try rep.representation(using: .png, properties: [:])!.write(to: url)
      }
    }
  }
}
