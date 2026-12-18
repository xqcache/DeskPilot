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
    paint(base, [0x55E5FF, 0x118CFF, 0x244BD7, 0x191F89], angle: -65)
    rim(base, 4, 0x2556BC, 0.4)
    let inset = tile(812, 812, 106, 182)
    rim(inset, 6, 0xE5FAFF, 0.34)

    func poly(_ points: [(Int, Int)], _ colors: [Int]) {
      let path = NSBezierPath()
      for (i, p) in points.enumerated() {
        let pt = NSPoint(x: p.0, y: p.1)
        if i == 0 { path.move(to: pt) } else { path.line(to: pt) }
      }
      path.close()
      paint(path, colors, angle: -60)
    }
    let tip = (817, 815)
    poly([(195, 538), tip, (461, 442)], [0xFFFFFF, 0xE4F5FF])
    poly([(461, 442), tip, (468, 248)], [0x50D1FF, 0x90C6FF])
    poly([(468, 248), (558, 366), (515, 399)], [0xB0E2FF, 0x79BFFF])
    poly([(515, 399), tip, (653, 190)], [0xFFFFFF, 0xC6E3FF])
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
