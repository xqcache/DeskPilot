import AppKit

typealias F = CGFloat
typealias C = NSColor
typealias P = NSPoint
typealias R = NSRect
typealias W = NSFont.Weight
let _ = NSApplication.shared
NSApp.appearance = NSAppearance(named: .aqua)
func c(_ v: Int, _ a: F = 1) -> C {
  C(srgbRed: F(v >> 16) / 255, green: F((v >> 8) & 255) / 255, blue: F(v & 255) / 255, alpha: a)
}
let ink = c(0x202536)
let sec = c(0x656D80)
let muted = c(0x81899C)
let blue = c(0x296AF4)
let link = c(0x215FDE)
let bg = c(0xF7F8FB)
let line = c(0xE6E9F0)
let wash = c(0xEEF3FF)
let gray = c(0xF0F2F6)
let white = C.white
let green = c(0x15996A)
let teal = c(0x11A597)
let orange = c(0xD7781C)
var g: CGContext { NSGraphicsContext.current!.cgContext }
func local(_ block: () -> Void) {
  g.saveGState()
  block()
  g.restoreGState()
}
func move(_ x: F, _ y: F, _ s: F = 1, _ block: () -> Void) {
  local {
    g.translateBy(x: x, y: y)
    g.scaleBy(x: s, y: s)
    block()
  }
}
func shadow(_ a: F = 0.07, _ b: F = 7, _ d: F = 2, _ block: () -> Void) {
  local {
    g.setShadow(offset: CGSize(width: 0, height: -d), blur: b, color: c(0x152342, a).cgColor)
    block()
  }
}
func box(_ x: F, _ y: F, _ w: F, _ h: F, _ r: F = 0) -> NSBezierPath {
  NSBezierPath(roundedRect: R(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}
func rect(_ x: F, _ y: F, _ w: F, _ h: F, _ r: F, _ color: C, _ stroke: C? = nil, _ lw: F = 1) {
  let p = box(x, y, w, h, r)
  color.setFill()
  p.fill()
  if let s = stroke {
    s.setStroke()
    p.lineWidth = lw
    p.stroke()
  }
}
func grad(_ x: F, _ y: F, _ w: F, _ h: F, _ r: F, _ colors: [C], _ ang: F = 90) {
  NSGradient(colors: colors)!.draw(in: box(x, y, w, h, r), angle: ang)
}
func poly(_ a: [(F, F)], _ color: C) {
  let p = NSBezierPath()
  for (i, v) in a.enumerated() {
    let pt = P(x: v.0, y: v.1)
    if i == 0 { p.move(to: pt) } else { p.line(to: pt) }
  }
  p.close()
  color.setFill()
  p.fill()
}
func circ(_ x: F, _ y: F, _ d: F, _ col: C) { rect(x - d / 2, y - d / 2, d, d, d / 2, col) }
func draw(_ img: NSImage, _ x: F, _ y: F, _ w: F, _ h: F) {
  img.draw(
    in: R(x: x, y: y, width: w, height: h), from: .zero, operation: .sourceOver, fraction: 1,
    respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
}
func sym(_ name: String, _ x: F, _ y: F, _ d: F = 16, _ col: C = sec, _ weight: W = .medium) {
  guard
    let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
      .withSymbolConfiguration(
        .init(pointSize: 22, weight: weight).applying(.init(paletteColors: [col])))
  else {
    print("symbol", name)
    return
  }
  let s = d / max(img.size.width, img.size.height)
  let w = img.size.width * s
  let h = img.size.height * s
  draw(img, x - w / 2, y - h / 2, w, h)
}
func trail(_ start: P, _ controls: [[F]], _ color: C, _ width: F, _ dotted: Bool = false) {
  let p = NSBezierPath()
  p.move(to: start)
  for a in controls {
    p.curve(
      to: P(x: a[4], y: a[5]), controlPoint1: P(x: a[0], y: a[1]),
      controlPoint2: P(x: a[2], y: a[3]))
  }
  p.lineCapStyle = .round
  p.lineWidth = width
  if dotted { p.setLineDash([4, 5], count: 2, phase: 0) }
  color.setStroke()
  p.stroke()
}
func sky(_ x: F, _ y: F, _ w: F, _ h: F, _ zoom: Bool = false, _ dark: Bool = false) {
  local {
    box(x, y, w, h, 12).addClip()
    grad(
      x, y, w, h, 0,
      dark
        ? [c(0x111736), c(0x5953A0), c(0xF79088), c(0x394B9F)]
        : [c(0x8BC5FC), c(0xD4E9FF), c(0xFFEDDA), c(0x9DCFF6)], 90)
    g.translateBy(x: x, y: y)
    g.scaleBy(x: w / 300, y: h / 330)
    if zoom {
      g.translateBy(x: -30, y: -28)
      g.scaleBy(x: 1.25, y: 1.25)
    }
    let sun = dark ? c(0xFFEDCD) : c(0xFFFDEE)
    circ(208, 94, 93, sun.withAlphaComponent(0.16))
    circ(208, 94, 67, sun.withAlphaComponent(0.21))
    circ(208, 94, 44, sun)
    for (i, v) in [(22, 84), (90, 107), (225, 76), (150, 124), (-12, 65)].enumerated() {
      rect(F(v.0), F(v.1), i % 2 == 0 ? 55 : 37, 2, 1, c(0xFFFFFF, 0.54))
    }
    for (x, y, s) in [(88, 62, 1.0), (116, 52, 0.72), (133, 77, 0.56)] as [(F, F, F)] {
      move(x, y, s) {
        trail(P(x: 0, y: 0), [[4, 0, 8, 1, 10, 5], [12, 0, 17, -2, 22, -3]], c(0x456398), 1.7)
      }
    }
    poly(
      [
        (0, 150), (60, 120), (122, 163), (178, 138), (194, 145), (251, 109), (300, 139), (300, 249),
        (0, 249),
      ], dark ? c(0x6D639E) : c(0xB5CCF2))
    poly(
      [
        (0, 192), (47, 152), (60, 155), (106, 110), (133, 144), (142, 141), (201, 184), (300, 151),
        (300, 245), (0, 245),
      ], dark ? c(0x444384) : c(0x85AFE8))
    poly(
      [(106, 110), (133, 144), (142, 141), (201, 184), (165, 179), (128, 159), (118, 135)],
      dark ? c(0x353063) : c(0x709AD6))
    poly([(77, 139), (106, 110), (128, 138), (112, 128), (107, 133), (98, 125)], c(0xFFFFFF, 0.9))
    poly(
      [(0, 155), (45, 171), (93, 176), (131, 202), (300, 226), (0, 226)],
      dark ? c(0x333264) : c(0x6394D1))
    poly(
      [(300, 138), (236, 169), (206, 173), (146, 216), (300, 224)], dark ? c(0x272259) : c(0x497FBF)
    )
    grad(0, 214, 300, 116, 0, dark ? [c(0x6867AB), c(0x2C3775)] : [c(0xACDFF7), c(0x468FD9)], 90)
    for i in 0..<18 {
      rect(
        F((i * 73) % 300), 218 + F((i * 13) % 80), F(12 + i % 4 * 9), 1.6, 0.8, c(0xFFFFFF, 0.43))
    }
    for i in 0..<2 {
      let color = i == 0 ? c(0x315F9F) : c(0x183E79)
      if i == 0 {
        poly([(0, 183), (135, 249), (0, 244)], color)
      } else {
        poly([(300, 204), (154, 275), (300, 283)], color)
      }
      for n in 0..<32 {
        let q = F(n) * 3.6
        let h = F(12 + (n * 83) % 32) * (1 - q / 138)
        let x = i == 0 ? q : 300 - q
        let y: F = (i == 0 ? 185 : 206) + q * 0.49
        poly([(x - h * 0.22, y + 4), (x, y - h), (x + h * 0.22, y + 4)], color)
      }
    }
    poly([(0, 240), (168, 306), (231, 330), (0, 330)], c(0x143465))
    for i in 0..<32 {
      let x = F(i * 5)
      let y = 243 + x * 0.40
      let h = F(19 + (i * 37) % 67) * (1 - x / 170)
      for j in 0...3 {
        let f = F(j)
        let k = y - h + f * h * 0.21
        poly(
          [
            (x - h * (0.09 + f * 0.022), k + h * 0.41), (x, k),
            (x + h * (0.09 + f * 0.022), k + h * 0.41),
          ], c(0x143465))
      }
    }
  }
}
func hero(_ x: F, _ y: F, _ w: F, _ h: F) {
  move(x, y) {
    local {
      box(0, 0, w, h, 18).addClip()
      grad(0, 0, w, h, 0, [c(0xE4EFFF), c(0xDBE9FF), c(0xC5E2FF)], 12)
      for (i, z) in [(620, 74), (515, 130), (700, 52), (440, 116)].enumerated() {
        let xp = F(z.0)
        let yp = F(z.1)
        let cl = c(0xFFFFFF, i % 2 == 0 ? 0.36 : 0.48)
        let path = NSBezierPath()
        path.move(to: P(x: xp - 110, y: h))
        path.curve(
          to: P(x: xp - 34, y: yp + 32), controlPoint1: P(x: xp - 113, y: yp + 50),
          controlPoint2: P(x: xp - 75, y: yp + 20))
        path.curve(
          to: P(x: xp + 65, y: yp + 42), controlPoint1: P(x: xp - 9, y: yp - 36),
          controlPoint2: P(x: xp + 65, y: yp - 8))
        path.line(to: P(x: xp + 106, y: h))
        path.close()
        cl.setFill()
        path.fill()
      }
      circ(608, 64, 118, c(0xFFFFFE, 0.23))
      circ(608, 64, 93, c(0xFFFFFE, 0.45))
      circ(608, 64, 70, c(0xFFF2CD))
      for (i, tint) in [0xA7CCFF, 0x7FB1FC, 0x518EED].enumerated() {
        let path = NSBezierPath()
        let y = F(i) * 20
        path.move(to: P(x: 300, y: h))
        path.curve(
          to: P(x: 530, y: 65 + y), controlPoint1: P(x: 398, y: 125),
          controlPoint2: P(x: 425, y: 10 + y * 1.6))
        path.curve(
          to: P(x: w, y: 25 + y * 2), controlPoint1: P(x: 635, y: 115 + y),
          controlPoint2: P(x: 637, y: 10 + y * 2))
        path.line(to: P(x: w, y: h))
        path.close()
        NSGradient(starting: c(tint, 0), ending: c(tint))!.draw(in: path, angle: 4)
      }
      for (x, y) in [(400, 27), (684, 52), (524, 102)] {
        sym("sparkle", F(x), F(y), 16, c(0xFFFFFF, 0.8))
      }
    }
  }
}
func desktop(_ x: F, _ y: F, _ w: F, _ h: F, _ dark: Bool = false) {
  local {
    box(x, y, w, h, 8).addClip()
    g.translateBy(x: x, y: y)
    g.scaleBy(x: w / 160, y: h / 100)
    grad(
      0, 0, 160, 100, 0,
      dark ? [c(0x111943), c(0x51256F), c(0xD64A85)] : [c(0x6F9EFF), c(0x86CBFF), c(0xFFEED5)], 40)
    for i in 0...2 {
      let p = NSBezierPath()
      let v = F(i) * 24
      p.move(to: P(x: -15, y: 42 + v))
      p.curve(
        to: P(x: 174, y: 0 + v), controlPoint1: P(x: 70, y: -23 + v),
        controlPoint2: P(x: 75, y: 120 + v))
      p.line(to: P(x: 174, y: 140))
      p.line(to: P(x: -15, y: 140))
      p.close()
      let color = (dark ? [0x6D54EA, 0x353378, 0x181D48] : [0x5AB9FF, 0x497AF7, 0x4846CA])[i]
      NSGradient(starting: c(color).blended(withFraction: 0.3, of: white)!, ending: c(color))!.draw(
        in: p, angle: 65)
    }
  }
}

func asset(_ name: String, _ width: Int, _ height: Int, draw: () -> Void) {
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width * 2, pixelsHigh: height * 2, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
    bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(
    cgContext: NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext, flipped: true)
  g.translateBy(x: 0, y: F(height) * 2)
  g.scaleBy(x: 2, y: -2)
  draw()
  NSGraphicsContext.restoreGraphicsState()
  try! bitmap.representation(using: .png, properties: [:])!.write(
    to: URL(fileURLWithPath: "Resources/Artwork/" + name + "@2x.png"))
}
asset("Flight", 738, 142) { hero(0, 0, 738, 142) }
for dark in [true, false] {
  asset(dark ? "Dusk" : "Lake", 396, 480) { sky(0, 0, 396, 480, false, dark) }
  asset(dark ? "Night" : "Day", 184, 114) { desktop(0, 0, 184, 114, dark) }
}
for i in 0...2 {
  asset(["Auto", "Light", "Dark"][i], 184, 107) {
    let x: F = 0
    move(0, -313) {
      for j in 0...1 {
        local {
          let dark = i == 2 || (i == 0 && j == 1)
          box(x + F(j) * 92, 313, 92, 107, 0).addClip()
          desktop(x, 313, 184, 107, dark)
          shadow(0.15, 7, 3) { rect(x + 29, 330, 126, 75, 7, dark ? c(0x222637) : white) }
          rect(x + 29, 330, 42, 75, 7, dark ? c(0x393E53) : c(0xE7ECF7))
          rect(x + 60, 330, 11, 75, 0, dark ? c(0x393E53) : c(0xE7ECF7))
          rect(x + 35, 349, 30, 9, 3, blue)
          for k in 0...2 {
            rect(x + 79, 349 + F(k) * 14, 64, 7, 3, dark ? c(0x555D71) : c(0xE8ECF3))
          }
          for k in 0..<3 {
            circ(x + 37 + F(k) * 6, 338, 3.5, [c(0xFF6459), c(0xFFBB3A), green][k])
          }
        }
      }

    }
  }
}
