import AppKit

// A D-shaped dial and its slider. The app artwork and menu template share
// the same silhouette in a 1024-point coordinate system.
enum DeskMark {
  static func outline() -> NSBezierPath {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: 242, y: 673))
    p.curve(
      to: NSPoint(x: 344, y: 787), controlPoint1: NSPoint(x: 242, y: 750),
      controlPoint2: NSPoint(x: 279, y: 787))
    p.line(to: NSPoint(x: 516, y: 787))
    p.curve(
      to: NSPoint(x: 795, y: 512), controlPoint1: NSPoint(x: 688, y: 787),
      controlPoint2: NSPoint(x: 795, y: 681))
    p.curve(
      to: NSPoint(x: 516, y: 237), controlPoint1: NSPoint(x: 795, y: 343),
      controlPoint2: NSPoint(x: 688, y: 237))
    p.line(to: NSPoint(x: 344, y: 237))
    p.curve(
      to: NSPoint(x: 242, y: 351), controlPoint1: NSPoint(x: 279, y: 237),
      controlPoint2: NSPoint(x: 242, y: 274))
    p.curve(
      to: NSPoint(x: 354, y: 351), controlPoint1: NSPoint(x: 242, y: 424),
      controlPoint2: NSPoint(x: 354, y: 424))
    p.line(to: NSPoint(x: 354, y: 346))
    p.line(to: NSPoint(x: 511, y: 346))
    p.curve(
      to: NSPoint(x: 678, y: 512), controlPoint1: NSPoint(x: 618, y: 346),
      controlPoint2: NSPoint(x: 678, y: 406))
    p.curve(
      to: NSPoint(x: 511, y: 678), controlPoint1: NSPoint(x: 678, y: 618),
      controlPoint2: NSPoint(x: 618, y: 678))
    p.line(to: NSPoint(x: 354, y: 678))
    p.line(to: NSPoint(x: 354, y: 673))
    p.curve(
      to: NSPoint(x: 242, y: 673), controlPoint1: NSPoint(x: 354, y: 600),
      controlPoint2: NSPoint(x: 242, y: 600))
    p.close()
    return p
  }
  static func slider() -> NSBezierPath {
    NSBezierPath(
      roundedRect: NSRect(x: 208, y: 461, width: 307, height: 102), xRadius: 51, yRadius: 51)
  }
  static func knob() -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: 428, y: 424, width: 176, height: 176))
  }
  static let menu: NSImage = {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
      let g = NSGraphicsContext.current!.cgContext
      g.saveGState()
      defer { g.restoreGState() }
      g.translateBy(x: 9, y: 9)
      g.scaleBy(x: 0.027, y: 0.027)
      g.translateBy(x: -502, y: -512)
      NSColor.black.setFill()
      outline().fill()
      slider().fill()
      knob().fill()
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "DeskPilot"
    return image
  }()
}
