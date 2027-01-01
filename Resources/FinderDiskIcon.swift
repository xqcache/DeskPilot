import AppKit

// The containing app owns the Finder Sync sidebar icon. Generate a separate
// neutral disk glyph from geometry, never replace the main DeskPilot icon.
@main
enum FinderDiskIcon {
  static func draw(_ pixels: Int) {
    let cg = NSGraphicsContext.current!.cgContext
    cg.scaleBy(x: CGFloat(pixels) / 32, y: CGFloat(pixels) / 32)
    NSColor(srgbRed: 0.54, green: 0.54, blue: 0.54, alpha: 1).setStroke()
    NSColor(srgbRed: 0.54, green: 0.54, blue: 0.54, alpha: 1).setFill()
    let shell = NSBezierPath()
    shell.lineWidth = 1.9
    shell.lineJoinStyle = .round
    shell.lineCapStyle = .round
    shell.move(to: NSPoint(x: 4, y: 12))
    shell.line(to: NSPoint(x: 9, y: 24))
    shell.curve(to: NSPoint(x: 12, y: 26), controlPoint1: NSPoint(x: 10, y: 25.4), controlPoint2: NSPoint(x: 11, y: 26))
    shell.line(to: NSPoint(x: 20, y: 26))
    shell.curve(to: NSPoint(x: 23, y: 24), controlPoint1: NSPoint(x: 21, y: 26), controlPoint2: NSPoint(x: 22, y: 25.4))
    shell.line(to: NSPoint(x: 28, y: 12))
    shell.stroke()
    let front = NSBezierPath(roundedRect: NSRect(x: 4, y: 5, width: 24, height: 9.5), xRadius: 2.4, yRadius: 2.4)
    front.lineWidth = 1.9
    front.stroke()
    NSBezierPath(ovalIn: NSRect(x: 21.5, y: 8.4, width: 2.6, height: 2.6)).fill()
  }

  static func render(_ n: Int, to url: URL) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(n)
    NSGraphicsContext.current = nil
    try rep.representation(using: .png, properties: [:])!.write(to: url)
  }

  static func main() throws {
    guard CommandLine.arguments.count == 2 else { throw CocoaError(.fileWriteInvalidFileName) }
    let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    for (prefix, sizes) in [("icon", [16, 32, 128, 256, 512]), ("sidebar", [16, 18, 24, 32])] {
      for size in sizes {
        for scale in [1, 2] {
          let suffix = scale == 2 ? "@2x" : ""
          try render(size * scale, to: dir.appendingPathComponent("\(prefix)_\(size)x\(size)\(suffix).png"))
        }
      }
    }
  }
}
