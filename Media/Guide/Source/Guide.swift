// Native, offline interaction diagrams. Coordinates are in the same 1020 × 720
// space as the design booklet. All pointer and keyboard input is illustrative.
let directory = URL(fileURLWithPath: "Media/Guide", isDirectory: true)
let pictures = try! FileManager.default.contentsOfDirectory(
  at: directory.deletingLastPathComponent().appending(path: "Promo/PNG"),
  includingPropertiesForKeys: nil
).filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
precondition(pictures.count == 27)
var cache = [URL: NSImage]()
func bitmap(_ url: URL) -> NSImage {
  if let image = cache[url] { return image }
  let image = NSImage(contentsOf: url)!
  cache[url] = image
  return image
}
func page(_ n: Int) { draw(bitmap(pictures[n - 1]), 0, 0, 1020, 720) }
func actual(_ name: String, _ x: F = 0, _ y: F = 0) {
  let img = bitmap(directory.appending(path: name + ".png"))
  draw(img, x, y, img.size.width, img.size.height)
}
func ease(_ tick: Int, _ a: Int, _ b: Int) -> F {
  let k = max(0, min(1, F(tick - a) / F(b - a)))
  return k * k * (3 - 2 * k)
}
func mix(_ a: F, _ b: F, _ k: F) -> F { a + (b - a) * k }
func mouseAt(_ tick: Int, _ points: [(Int, F, F)], _ clicks: [Int] = [], _ held: Bool = false) {
  var (at, x, y) = points.first!
  for (moment, xx, yy) in points.dropFirst() {
    if tick < moment {
      let u = ease(tick, at, moment)
      x = mix(x, xx, u)
      y = mix(y, yy, u)
      break
    }
    (at, x, y) = (moment, xx, yy)
  }
  if held { circ(x, y, 34, blue.withAlphaComponent(0.20)) }
  for click in clicks where tick >= click && tick < click + 8 {
    let v = F(tick - click) / 8
    let d = 12 + v * 18
    circ(x, y, 2 * d, blue.withAlphaComponent(0.25 * (1 - v)))
    rect(x - d, y - d, 2 * d, 2 * d, d, .clear, blue.withAlphaComponent(1 - v), 2.8)
  }
  move(x, y, held ? 0.87 : 1) {
    let path = NSBezierPath()
    let coords: [(F, F)] = [(0, 0), (1, 23), (7, 17), (12, 27), (16, 25), (11, 15), (20, 15)]
    path.move(to: .zero)
    for p in coords.dropFirst() { path.line(to: P(x: p.0, y: p.1)) }
    path.close()
    path.lineJoinStyle = .round
    path.lineWidth = 3.4
    shadow(0.34, 3, 1) {
      white.setStroke()
      path.stroke()
    }
    c(0x101520).setFill()
    path.fill()
  }
}
func typing(_ text: String, _ tick: Int, _ a: Int, _ b: Int) -> String {
  String(text.prefix(max(0, min(text.count, (tick - a) * text.count / (b - a)))))
}
func popup(_ x: F, _ y: F, _ w: F, _ labels: [String], _ current: Int, _ hover: Int) {
  shadow(0.18, 14, 5) { rect(x, y, w, 12 + F(labels.count) * 32, 12, c(0xFCFCFE), line) }
  for (index, title) in labels.enumerated() {
    let yy = y + 22 + F(index) * 32
    let fg = index == hover ? white : ink
    if index == hover { rect(x + 5, yy - 15, w - 10, 30, 7, blue) }
    if index == current { sym("checkmark", x + 19, yy, 13, fg, .semibold) }
    t(title, x + 34, yy, 14, fg)
  }
}
func film(
  _ name: String, _ crop: R, _ ticks: Int, _ captions: [(Int, String)], _ content: (Int) -> Void
) {
  if CommandLine.arguments.count > 1 && !CommandLine.arguments.contains(name) { return }
  cache.removeAll()
  let width = Int(crop.width)
  let height = Int(crop.height) + 54
  let proc = Process()
  let pipe = Pipe()
  let dst = directory.appending(path: name + ".gif")
  proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
  proc.arguments = [
    "ffmpeg", "-y", "-nostdin", "-hide_banner", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt",
    "rgba", "-video_size", "\(width)x\(height)", "-framerate", "25/4", "-i", "pipe:0",
    "-filter_complex",
    "scale='min(672,iw)':-2:flags=lanczos,split[a][b];[a]palettegen=max_colors=192:stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle",
    "-loop", "0", "-final_delay", "90", dst.path,
  ]
  proc.standardInput = pipe
  try! proc.run()
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: width * 4, bitsPerPixel: 32)!
  let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
  // Keep one sample every 160 ms and hold the final frame so the result is easy to read.
  for tick in stride(from: 0, to: ticks, by: 2) {
    autoreleasepool {
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
      ctx.saveGState()
      ctx.translateBy(x: 0, y: F(height))
      ctx.scaleBy(x: 1, y: -1)
      rect(0, 0, F(width), F(height), 0, bg)
      local {
        ctx.translateBy(x: -crop.minX, y: -crop.minY)
        content(tick)
      }
      let base = crop.height
      let step = captions.lastIndex(where: { $0.0 <= tick })!
      rect(0, base, F(width), 54, 0, c(0x15243E))
      rect(18, base + 11, 48, 28, 9, blue)
      center(String(format: "%02d", step + 1), 42, base + 25, 15, white, .bold)
      t(captions[step].1, 81, base + 25, 16, white, .medium)
      end("DeskPilot", F(width) - 20, base + 25, 14, c(0xB4CCFA), .semibold)
      rect(0, base + 51, F(width) * F(tick + 1) / F(ticks), 3, 0, c(0x61ABFF))
      ctx.restoreGState()
      NSGraphicsContext.restoreGraphicsState()
      pipe.fileHandleForWriting.write(
        Data(bytesNoCopy: rep.bitmapData!, count: width * height * 4, deallocator: .none))
    }
  }
  pipe.fileHandleForWriting.closeFile()
  proc.waitUntilExit()
  precondition(proc.terminationStatus == 0)
  print("Rendered \(name) · \((ticks+1)/2) frames")
}
let panel = R(x: 220, y: 50, width: 792, height: 650)
