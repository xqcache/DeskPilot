import AppKit
import ScreenCaptureKit

// This integration check never accepts an arbitrary PID or window ID.
enum PinCheck {
  // Poll WindowServer independently of the main thread. Sampling only after
  // mouseUp misses a source poking through during a synchronous AX round-trip.
  private final class Coverage {
    private let queue = DispatchQueue(label: "DeskPilot.pin-fixture.bounds")
    private let timer: DispatchSourceTimer
    private var samples = 0
    private var misses = 0
    init(source: CGWindowID, panel: Int) {
      timer = DispatchSource.makeTimerSource(queue: queue)
      let displays = PinGeometry.displays
      timer.schedule(deadline: .now(), repeating: .milliseconds(5))
      timer.setEventHandler { [weak self] in
        guard let self,
          let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return }
        func bounds(_ id: CGWindowID) -> CGRect? {
          guard
            let row = windows.first(where: { $0[kCGWindowNumber as String] as? CGWindowID == id }),
            let rect = row[kCGWindowBounds as String] as? NSDictionary
          else { return nil }
          return CGRect(dictionaryRepresentation: rect)
        }
        guard let cover = bounds(CGWindowID(panel)) else { return }
        self.samples += 1
        guard let frame = bounds(source), PinGeometry.overlaps(frame, displays: displays) else {
          return
        }
        let picture = PinFrame.picture(cover)
        if !picture.insetBy(dx: -1, dy: -1).contains(frame) {
          self.misses += 1
          if self.misses <= 3 { print("exposed source", frame, "overlay", picture) }
        }
      }
      timer.resume()
    }
    func finish(_ label: String) -> Bool {
      timer.cancel()
      return queue.sync {
        print(label, "samples", samples, "uncovered", misses)
        return samples > 10 && misses == 0
      }
    }
    deinit { timer.cancel() }
  }
  // Simulate a document declining the first close. The other window of this
  // process must survive both attempts. Restore after minimizing for the next test.
  private final class FixtureDelegate: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    func controlTextDidBeginEditing(_ notification: Notification) {
      (notification.object as? NSTextField)?.window?.title = "DeskPilot · 编辑中"
    }
    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSTextField else { return }
      field.window?.title = "DeskPilot · 输入 " + String(field.stringValue.count)
    }
    var rejected = false
    func windowShouldClose(_ sender: NSWindow) -> Bool {
      if rejected { return true }
      rejected = true
      sender.title = "DeskPilot · 取消关闭"
      return false
    }
    func windowDidMiniaturize(_ notification: Notification) {
      guard let window = notification.object as? NSWindow else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
        window.title = "DeskPilot · 完成最小化"
        window.deminiaturize(nil)
      }
    }
  }
  @MainActor static func fixture() {
    NSApp.setActivationPolicy(.regular)
    let target = NSWindow(
      contentRect: NSRect(x: 75, y: 125, width: 681, height: 360),
      styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false
    )
    let delegate = FixtureDelegate()
    target.delegate = delegate
    target.minSize = NSSize(width: 420, height: 270)
    let other = NSWindow(
      contentRect: NSRect(x: 820, y: 120, width: 256, height: 110),
      styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    other.title = "DeskPilot · 对照窗口"
    other.isReleasedWhenClosed = false
    other.orderFrontRegardless()
    target.title = "DeskPilot · 置顶测试"
    target.isReleasedWhenClosed = false
    target.animationBehavior = .none
    let picture = NSImageView(image: Art.image("Day"))
    // A bright, empty perimeter makes even a one-pixel black fringe measurable.
    target.appearance = NSAppearance(named: .aqua)
    target.backgroundColor = .white
    picture.frame = CGRect(x: 48, y: 48, width: 585, height: 264)
    picture.autoresizingMask = [.width, .height]
    target.contentView?.addSubview(picture)
    let field = NSTextField(frame: NSRect(x: 200, y: 158, width: 281, height: 72))
    field.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
    field.delegate = delegate
    target.contentView?.addSubview(field)
    var night = false
    Timer.scheduledTimer(withTimeInterval: 0.16, repeats: true) { _ in
      night.toggle()
      picture.image = Art.image(night ? "Night" : "Day")
      target.displayIfNeeded()
    }
    target.setContentSize(NSSize(width: 681, height: 360))
    target.makeKeyAndOrderFront(nil)
    target.makeFirstResponder(nil)
    // Report only the fixture's focus state, never any key contents.
    NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { event in
      guard event.window == target else {
        target.title = "DeskPilot · 未命中窗口"
        return event
      }
      let hit = field.frame.contains(event.locationInWindow)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
        target.title = "DeskPilot · 测试命中 \(hit) 编辑 \(field.currentEditor() != nil) @\(event.locationInWindow) \(field.frame)"
      }
      return event
    }
    target.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline: .now() + 55) { [delegate, other] in
      withExtendedLifetime(delegate) { other.orderOut(nil) }
      target.orderOut(nil)
      exit(0)
    }
  }
  // Inspect only our own test panel. The desktop and other apps are never
  // captured by this check, and no image or pixel data is written to disk.
  @MainActor private static func checkEdges(_ mirror: Mirror, _ state: String) async throws -> Bool
  {
    let windows = try await SCShareableContent.excludingDesktopWindows(
      true, onScreenWindowsOnly: true)
    guard
      let window = windows.windows.first(where: {
        $0.owningApplication?.processID == getpid() && Int($0.windowID) == mirror.panel.windowNumber
      })
    else {
      print("test panel unavailable")
      return false
    }
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let config = SCStreamConfiguration()
    config.ignoreShadowsSingleWindow = true
    config.shouldBeOpaque = false
    config.backgroundColor = CGColor.clear
    config.showsCursor = false
    let scale = CGFloat(filter.pointPixelScale)
    config.width = Int((window.frame.width * scale).rounded())
    config.height = Int((window.frame.height * scale).rounded())
    let image = try await SCScreenshotManager.captureImage(
      contentFilter: filter, configuration: config)
    let rep = NSBitmapImageRep(cgImage: image)
    let insetX = Int((PinFrame.side * scale).rounded())
    let insetY = Int((PinFrame.end * scale).rounded())
    let side = Int(25 * scale)
    var counts = [Int]()
    let darkFrame =
      mirror.panel.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    // In dark mode the blue-gray rim itself is dark, but never pure black.
    let limit: CGFloat = darkFrame ? 0.11 : 0.52
    func isDark(_ x: Int, _ y: Int) -> Bool {
      guard let pixel = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return true }
      return pixel.alphaComponent > 0.5
        && max(pixel.redComponent, pixel.greenComponent, pixel.blueComponent) < limit
    }
    for right in [false, true] {
      for top in [false, true] {
        var dark = 0
        for u in 0..<side {
          let x = right ? image.width - 1 - insetX - u : insetX + u
          for v in 0..<side {
            if u > Int(scale * 7) && v > Int(scale * 7) { continue }
            let y = top ? insetY + v : image.height - 1 - insetY - v
            if isDark(x, y) { dark += 1 }
          }
        }
        counts.append(dark)
      }
    }
    var edges = 0
    for x in (insetX + side)..<(image.width - insetX - side) {
      if isDark(x, insetY) { edges += 1 }
      if isDark(x, image.height - insetY - 1) { edges += 1 }
    }
    for y in (insetY + side)..<(image.height - insetY - side) {
      if isDark(insetX, y) { edges += 1 }
      if isDark(image.width - insetX - 1, y) { edges += 1 }
    }
    let width = image.width - 2 * insetX
    let height = image.height - 2 * insetY
    let inside = [
      (width / 2, 6), (width / 2, height - 7), (6, height / 2), (width - 7, height / 2),
    ]
    let covered = inside.allSatisfy { x, y in
      (rep.colorAt(x: insetX + x, y: insetY + y)?.alphaComponent ?? 0) > 0.95
    }
    if !covered {
      print(
        "transparent bands inside picture", state,
        inside.map { x, y in rep.colorAt(x: insetX + x, y: insetY + y)?.alphaComponent ?? 0 })
    }
    let alphas = [insetX, image.width - 1 - insetX].flatMap { x in
      [insetY, image.height - 1 - insetY].map { y in rep.colorAt(x: x, y: y)?.alphaComponent ?? 1 }
    }
    // At least both lower corners must show the desktop, not a painted backing.
    let clear = alphas.filter { $0 < 0.15 }.count
    print("corner dark pixels", state, counts, "straight edges", edges, "clear corners", clear)
    return covered && clear >= 2 && edges == 0 && counts.allSatisfy { $0 == 0 }
  }
  @MainActor static func run() async -> Int32 {
    for _ in 0..<5 where !CGPreflightScreenCaptureAccess() {
      try? await Task.sleep(for: .milliseconds(500))
    }
    guard CGPreflightScreenCaptureAccess() else {
      print("SKIP: no existing screen permission")
      return 77
    }
    print("Accessibility", AXIsProcessTrusted())
    let child = Process()
    child.executableURL = Bundle.main.executableURL
    child.arguments = ["--pin-fixture"]
    do {
      try child.run()
      defer { if child.isRunning { child.terminate() } }
      try await Task.sleep(for: .milliseconds(500))
      let content = try await SCShareableContent.excludingDesktopWindows(
        true, onScreenWindowsOnly: true)
      guard
        let w = content.windows.first(where: {
          $0.owningApplication?.processID == child.processIdentifier && $0.windowLayer == 0
            && $0.title == "DeskPilot · 置顶测试"
        }),
        let other = content.windows.first(where: {
          $0.owningApplication?.processID == child.processIdentifier && $0.windowLayer == 0
            && $0.title == "DeskPilot · 对照窗口"
        })
      else {
        print("fixture unavailable")
        return 2
      }
      let placement = PinPlacement(id: w.windowID, pid: child.processIdentifier)
      guard let original = placement.current else { return 3 }
      // Establish an unobstructed source before testing the separate covered case.
      NSRunningApplication(processIdentifier: child.processIdentifier)?.activate(options: [])
      let pins = Pins()
      var prefs = Preferences()
      prefs.pin = true
      defer { pins.stop() }
      let appFrame = PinGeometry.appKit(original, top: PinGeometry.top)
      let target = PickTarget(
        source: w.windowID, pid: child.processIdentifier, frame: appFrame, unpin: false)
      pins.select(target, prefs)
      for _ in 0..<40 {
        try await Task.sleep(for: .milliseconds(100))
        if pins.pinned[w.windowID]?.panel.isVisible == true { break }
      }
      guard let mirror = pins.pinned[w.windowID], mirror.panel.isVisible else {
        print("select failed", pins.issue)
        return 5
      }
      mirror.panel.appearance = NSAppearance(named: .aqua)
      func event(_ kind: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, clicks: Int = 1) -> NSEvent
      {
        NSEvent.mouseEvent(
          with: kind, location: CGPoint(x: x + PinFrame.side, y: y + PinFrame.end),
          modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: mirror.panel.windowNumber,
          context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
      }
      let outside = CGPoint(x: appFrame.minX - 120, y: appFrame.minY - 180)
      let center = CGPoint(x: appFrame.midX, y: appFrame.midY)
      func point(_ p: CGPoint) {
        mirror.pointerLocation = { p }
        mirror.updatePassThrough(at: p)
      }
      point(outside)
      try await Task.sleep(for: .milliseconds(460))
      let idleEdges = try await checkEdges(mirror, "collapsed")
      let bar = mirror.view
      let idle =
        bar.phase == 0 && bar.lights.allSatisfy { $0.isHidden }
        && bar.chrome.outline.contains(bar.chrome.pinCenter)
      point(center)
      try await Task.sleep(for: .milliseconds(100))
      let mid = bar.phase
      point(outside)
      try await Task.sleep(for: .milliseconds(175))
      point(center)
      try await Task.sleep(for: .milliseconds(460))
      let hoverEdges = try await checkEdges(mirror, "expanded")
      mirror.panel.appearance = NSAppearance(named: .darkAqua)
      try await Task.sleep(for: .milliseconds(360))
      let darkEdges = try await checkEdges(mirror, "dark")
      mirror.panel.appearance = NSAppearance(named: .aqua)
      try await Task.sleep(for: .milliseconds(360))
      let reversed = bar.phase == 1 && bar.expanded && mirror.pictureFrame == appFrame
      let moving = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || (mid > 0 && mid < 1)
      print("collapsed", idle, "mid-phase", mid, "reverse without shifting", reversed)
      try await Task.sleep(for: .milliseconds(100))
      let exact =
        mirror.panel.isVisible
        && PinGeometry.near(mirror.pictureFrame, PinGeometry.appKit(original, top: PinGeometry.top))
      let hidden =
        placement.current.map { !PinGeometry.overlaps($0, displays: PinGeometry.displays) } ?? false
      print(
        "source", original, "mirror", mirror.pictureFrame, "same size and origin", exact, "hidden",
        hidden)
      if !AXIsProcessTrusted() {
        print("No accessibility. Skipping interactive checks.")
        return idleEdges && hoverEdges && darkEdges && exact ? 77 : 1
      }
      let contentRouted = mirror.panel.ignoresMouseEvents
        && NSWindow.windowNumber(at: center, belowWindowWithWindowNumber: mirror.panel.windowNumber)
          == Int(w.windowID)
      var lightsOK = bar.lights.count == 3
      for button in bar.lights {
        point(mirror.panel.convertPoint(toScreen: CGPoint(x: button.frame.midX, y: button.frame.midY)))
        lightsOK = lightsOK && !mirror.panel.ignoresMouseEvents && bar.lights.allSatisfy { $0.showingSymbol }
      }
      let titlePoint = CGPoint(x: bar.picture.midX, y: bar.chrome.headerY)
      point(mirror.panel.convertPoint(toScreen: titlePoint))
      lightsOK = lightsOK && bar.lights.allSatisfy { !$0.showingSymbol }
      print("native content input", contentRouted, "traffic light hover", lightsOK)
      let before = mirror.samples
      let goal = CGPoint(x: mirror.pictureFrame.minX + 114, y: mirror.pictureFrame.minY + 73)
      if mirror.independent {
        mirror.panel.setFrame(
          PinFrame.outer(CGRect(origin: goal, size: original.size)), display: true)
      } else {
        let x = titlePoint.x - PinFrame.side
        let y = titlePoint.y - PinFrame.end
        mirror.panel.contentView?.mouseDown(with: event(.leftMouseDown, x, y))
        point(outside)
        try await Task.sleep(for: .milliseconds(185))
        guard bar.expanded else {
          print("collapsed while dragging")
          return 9
        }
        mirror.panel.contentView?.mouseDragged(with: event(.leftMouseDragged, x + 114, y + 73))
        mirror.panel.contentView?.mouseUp(with: event(.leftMouseUp, x, y))
        point(center)
      }
      try await Task.sleep(for: .milliseconds(850))
      let expected = CGRect(origin: goal, size: original.size)
      let dragged = PinGeometry.near(mirror.pictureFrame, expected)
      let aligned =
        placement.current.map {
          PinGeometry.near(PinGeometry.appKit($0, top: PinGeometry.top), mirror.pictureFrame)
        } ?? false
      let live = mirror.samples - before
      print(
        "drag", dragged, "source aligned", aligned, "live frames", live, "size preserved",
        mirror.pictureFrame.size == original.size)
      let single = mirror.independent ? hidden : aligned
      let chrome =
        idle && reversed && moving && bar.lights.count == 3
        && bar.lights.allSatisfy { !$0.isHidden && $0.isEnabled }
      let coverage = Coverage(source: w.windowID, panel: mirror.panel.windowNumber)
      var resized = true
      var final = expected
      for (fx, fy, dx, dy) in [
        (0.0, 0.5, 18.0, 0.0), (1, 0.5, 94, 0), (0.5, 1, 0, 32), (0.5, 0, 0, 15), (1, 0, -27, -31),
        (0, 1, -14, 21), (0, 0, 16, 14), (1, 1, 32, -15),
      ] {
        let x = 1 + fx * (final.width - 2)
        let y = 1 + fy * (final.height - 2)
        let v = mirror.panel.contentView!
        let move = event(.mouseMoved, x, y)
        v.mouseMoved(with: move)
        let edge = PinBorder.hit(move.locationInWindow, in: bar.picture)
        if edge.isEmpty || NSCursor.current != edge.cursor {
          print("cursor mismatch", fx, fy)
          resized = false
        }
        v.mouseDown(with: event(.leftMouseDown, x, y))
        v.mouseDragged(with: event(.leftMouseDragged, x + dx, y + dy))
        v.mouseUp(with: event(.leftMouseUp, x, y))
        final = CGRect(
          x: final.minX + (fx == 0 ? dx : 0), y: final.minY + (fy == 0 ? dy : 0),
          width: final.width + (fx == 0 ? -dx : dx), height: final.height + (fy == 0 ? -dy : dy))
        try await Task.sleep(for: .milliseconds(180))
        let match = PinGeometry.near(mirror.pictureFrame, final)
        let sourceMatches =
          mirror.independent
          || placement.current.map {
            PinGeometry.near(PinGeometry.appKit($0, top: PinGeometry.top), final)
          } == true
        if !match || !sourceMatches {
          print(
            "resize mismatch", fx, fy, "expected", final, "got", mirror.pictureFrame, "source",
            placement.current as Any)
          resized = false
          break
        }
      }
      // Reverse the direction with the button held, on all sides and corners.
      // NSEvent locations must be converted again after the panel origin changes.
      var steps = 0
      for (fx, fy) in [(0.0, 0.5), (1, 0.5), (0.5, 1), (0.5, 0), (1, 0), (0, 1), (0, 0), (1, 1)] {
        let x = 2 + fx * (final.width - 4)
        let y = 2 + fy * (final.height - 4)
        bar.mouseDown(with: event(.leftMouseDown, x, y))
        for offset: CGFloat in [32, 64, 112, 48, 0, -42, -80, -96, -36, 0] {
          let dx = (2 * fx - 1) * offset
          let dy = (2 * fy - 1) * (fx == 0.5 ? offset : -offset)
          let screen = CGPoint(x: final.minX + x + dx, y: final.minY + y + dy)
          let visible = mirror.pictureFrame
          bar.mouseDragged(
            with: event(.leftMouseDragged, screen.x - visible.minX, screen.y - visible.minY))
          try await Task.sleep(for: .milliseconds(12))
          let expected = CGRect(
            x: final.minX + (fx == 0 ? dx : 0), y: final.minY + (fy == 0 ? dy : 0),
            width: final.width + (fx == 0 ? -dx : dx), height: final.height + (fy == 0 ? -dy : dy))
          for _ in 0..<24 {
            if PinGeometry.near(mirror.pictureFrame, expected),
              mirror.independent
                || placement.current.map({
                  PinGeometry.near(PinGeometry.appKit($0, top: PinGeometry.top), expected)
                }) == true
            {
              break
            }
            try await Task.sleep(for: .milliseconds(4))
          }
          if !PinGeometry.near(mirror.pictureFrame, expected)
            || (!mirror.independent
              && placement.current.map {
                PinGeometry.near(PinGeometry.appKit($0, top: PinGeometry.top), expected)
              } != true)
          {
            if resized {
              print(
                "continuous drag mismatch", fx, fy, offset, expected, mirror.pictureFrame,
                placement.current as Any)
            }
            resized = false
          }
          if (fx == 1 && fy == 0.5 || fx == 0.5 && fy == 1) && offset == -96 {
            try await Task.sleep(for: .milliseconds(44))
            print("live content rect", bar.video.contentsRect)
            let midEdges = try await checkEdges(mirror, fx == 1 ? "live-width" : "live-height")
            resized = resized && midEdges
          }
          steps += 1
        }
        bar.mouseUp(with: event(.leftMouseUp, x, y))
      }
      print("continuous drag steps", steps)
      // New requests must supersede older pointer samples without ever
      // exposing the previous source or losing the last requested frame.
      let base = CGPoint(x: final.minX + 2, y: final.maxY - 2)
      bar.mouseDown(with: event(.leftMouseDown, 2, final.height - 2))
      for i in 0..<32 {
        let delta = CGFloat((i % 8) - 4) * 24
        let rect = mirror.pictureFrame
        bar.mouseDragged(
          with: event(.leftMouseDragged, base.x + delta - rect.minX, base.y + delta - rect.minY))
        try await Task.sleep(for: .milliseconds(5))
      }
      let rect = mirror.pictureFrame
      bar.mouseDragged(with: event(.leftMouseDragged, base.x - rect.minX, base.y - rect.minY))
      bar.mouseUp(with: event(.leftMouseUp, 2, final.height - 2))
      try await Task.sleep(for: .milliseconds(360))
      let quick =
        PinGeometry.near(mirror.pictureFrame, final)
        && (mirror.independent
          || placement.current.map {
            PinGeometry.near(PinGeometry.appKit($0, top: PinGeometry.top), final)
          } == true)
      print("rapid reverse drag", quick)
      resized = resized && quick
      // The application, not DeskPilot, imposes a larger minimum. The
      // opposite corner must remain stationary when the source clamps the size.
      bar.mouseDown(with: event(.leftMouseDown, 2, final.height - 2))
      bar.mouseDragged(with: event(.leftMouseDragged, final.width - 200, 120))
      try await Task.sleep(for: .milliseconds(260))
      let limited = mirror.pictureFrame
      let minimumOK =
        limited.width >= 419 && limited.height >= 269 && limited.width < final.width
        && limited.height < final.height && abs(limited.maxX - final.maxX) <= 1
        && abs(limited.minY - final.minY) <= 1
        && (mirror.independent
          || placement.current.map {
            PinGeometry.near(PinGeometry.appKit($0, top: PinGeometry.top), limited)
          } == true)
      print("application minimum and fixed opposite corner", minimumOK, limited)
      bar.mouseDragged(with: event(.leftMouseDragged, base.x - limited.minX, base.y - limited.minY))
      bar.mouseUp(with: event(.leftMouseUp, 2, final.height - 2))
      try await Task.sleep(for: .milliseconds(300))
      resized = resized && minimumOK && PinGeometry.near(mirror.pictureFrame, final)
      let dragCovered = coverage.finish("resize coverage")
      let sampleCount = mirror.samples
      try await Task.sleep(for: .milliseconds(420))
      let resizedEdges = try await checkEdges(mirror, "resized")
      resized = resized && mirror.samples > sampleCount
      print(
        "native frame", chrome, "4 edges and 4 corners", resized, "final frame", mirror.pictureFrame
      )
      prefs.clickThrough = true
      prefs.opacity = 0.6
      pins.update(prefs)
      mirror.updatePassThrough(at: CGPoint(x: final.minX + 2, y: final.midY))
      let borderActive = !mirror.panel.ignoresMouseEvents
      mirror.updatePassThrough(at: mirror.panel.convertPoint(toScreen: bar.chrome.pinCenter))
      let closeActive = !mirror.panel.ignoresMouseEvents
      mirror.updatePassThrough(at: CGPoint(x: final.midX, y: final.midY))
      let configured =
        borderActive && closeActive && mirror.panel.ignoresMouseEvents
        && abs(mirror.panel.alphaValue - 0.6) < 0.01
      let rows =
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] ?? []
      let point = CGPoint(x: mirror.pictureFrame.midX, y: mirror.pictureFrame.midY)
      let hit = PickTarget.hit(
        point, in: rows, desktopTop: PinGeometry.top, mirrors: pins.mirrorWindows(),
        pinned: Set(pins.pinned.keys), hitID: w.windowID)
      guard let hit, hit.source == w.windowID, hit.unpin else {
        print("pin hit failed")
        return 6
      }
      let cover = NSWindow(
        contentRect: final.insetBy(dx: 70, dy: 65), styleMask: .titled, backing: .buffered,
        defer: false)
      cover.title = "DeskPilot · 测试普通窗口顺序"
      cover.level = .normal
      cover.isReleasedWhenClosed = false
      defer { cover.orderOut(nil) }
      func sourceInFront() -> Bool? {
        let info =
          CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
          ?? []
        let ids = info.filter { $0[kCGWindowLayer as String] as? Int == 0 }.compactMap {
          $0[kCGWindowNumber as String] as? CGWindowID
        }
        guard let i = ids.firstIndex(of: w.windowID),
          let j = ids.firstIndex(of: CGWindowID(cover.windowNumber))
        else { return nil }
        return i < j
      }
      cover.orderFrontRegardless()
      try await Task.sleep(for: .milliseconds(120))
      func visibleTitle(_ id: CGWindowID) -> String? {
        let rows =
          CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        return rows?.first {
          $0[kCGWindowNumber as String] as? CGWindowID == id
            && $0[kCGWindowOwnerPID as String] as? pid_t == child.processIdentifier
        }?[kCGWindowName as String] as? String
      }
      let covered = sourceInFront() == false || mirror.independent
      // Start with an unrelated normal window directly behind the mirror.
      // Mouse input must reach the pinned source, never the intervening window.
      mirror.pointerLocation = { outside }
      mirror.updatePassThrough()
      prefs.clickThrough = false
      pins.update(prefs)
      mirror.pointerLocation = { point }
      mirror.updatePassThrough()
      try await Task.sleep(for: .milliseconds(260))
      // Synthetic input is confined to the private fixture and its own panel.
      let local = mirror.panel.convertPoint(fromScreen: point).applying(
        CGAffineTransform(translationX: -35, y: 11))
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        mirror.panel.sendEvent(event(type, local.x - PinFrame.side, local.y - PinFrame.end))
      }
      try await Task.sleep(for: .milliseconds(350))
      let routedOverCover = mirror.panel.ignoresMouseEvents
        && NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == Int(w.windowID)
      print("input over covering window", routedOverCover, "source in front", sourceInFront() as Any,
        "pass", mirror.panel.ignoresMouseEvents, "expected", w.windowID, "panel", mirror.panel.windowNumber,
        "hit", NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0),
        "below", NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: mirror.panel.windowNumber))
      mirror.pointerLocation = { outside }
      mirror.updatePassThrough()
      let focused = NSRunningApplication(processIdentifier: child.processIdentifier)?.isActive == true
      print("field after click", visibleTitle(w.windowID) ?? "nil")
      if routedOverCover && focused && child.isRunning {
        for down in [true, false] {
          let key = CGEvent(keyboardEventSource: nil, virtualKey: 18, keyDown: down)
          key?.keyboardSetUnicodeString(stringLength: 1, unicodeString: [49])
          key?.postToPid(child.processIdentifier)
        }
      }
      try await Task.sleep(for: .milliseconds(220))
      let typed = visibleTitle(w.windowID)?.hasPrefix("DeskPilot · 输入 ") == true
      print("field after typing", visibleTitle(w.windowID) ?? "nil")
      print("source active", focused, "clicked text field accepted input after pointer left", typed)
      cover.orderFrontRegardless()
      try await Task.sleep(for: .milliseconds(120))
      pins.select(hit, prefs)
      try await Task.sleep(for: .milliseconds(280))
      let handoff = PinGeometry.appKit(final, top: PinGeometry.top)
      let restored = placement.current.map { PinGeometry.near(handoff, $0) } ?? false
      let raised = sourceInFront() == true
      cover.orderFrontRegardless()
      try await Task.sleep(for: .milliseconds(420))
      let normal = sourceInFront() == false
      print("initially covered", covered, "raised on unpin", raised, "normal stacking", normal)
      cover.orderOut(nil)
      print("restored", restored, "overlay removed", !mirror.panel.isVisible)
      prefs.clickThrough = false
      pins.toggle(w, prefs)
      for _ in 0..<22 {
        try await Task.sleep(for: .milliseconds(100))
        if pins.pinned[w.windowID]?.panel.isVisible == true { break }
      }
      guard let next = pins.pinned[w.windowID], next.panel.isVisible else {
        print("list pin failed")
        return 7
      }
      let click = NSEvent.mouseEvent(
        with: .leftMouseDown,
        location: CGPoint(x: next.view.picture.midX, y: next.view.picture.midY), modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: next.panel.windowNumber,
        context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!
      next.panel.contentView?.mouseDown(with: click)
      let contentKept = next.panel.isVisible && !next.view.dragging
      let nextCenter = CGPoint(x: next.pictureFrame.midX, y: next.pictureFrame.midY)
      next.pointerLocation = { nextCenter }
      next.updatePassThrough()
      try await Task.sleep(for: .milliseconds(440))
      let header = CGPoint(x: next.view.picture.midX, y: next.view.chrome.headerY)
      let double = NSEvent.mouseEvent(
        with: .leftMouseDown, location: header, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: next.panel.windowNumber,
        context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!
      next.panel.contentView?.mouseDown(with: double)
      try await Task.sleep(for: .milliseconds(200))
      let closed =
        pins.pinned.isEmpty && !next.panel.isVisible
        && placement.current.map { PinGeometry.near(handoff, $0) } == true
      print(
        "opacity and click-through", configured, "pick unpin", hit.unpin,
        "list pin and double-click release", closed)
      cover.orderFrontRegardless()
      prefs.clickThrough = true
      pins.toggle(w, prefs)
      for _ in 0..<22 {
        try await Task.sleep(for: .milliseconds(100))
        if pins.pinned[w.windowID]?.panel.isVisible == true { break }
      }
      guard let last = pins.pinned[w.windowID] else { return 10 }
      last.pointerLocation = { outside }
      try await Task.sleep(for: .milliseconds(450))
      let pinPoint = last.panel.convertPoint(toScreen: last.view.chrome.pinCenter)
      last.updatePassThrough(at: pinPoint)
      let accessible =
        !last.panel.ignoresMouseEvents && last.view.pin.frame.contains(last.view.chrome.pinCenter)
      last.view.pin.performClick(nil)
      try await Task.sleep(for: .milliseconds(280))
      let pinOK =
        accessible && pins.pinned.isEmpty && !last.panel.isVisible && placement.current != nil
        && sourceInFront() == true
      print("pin release during pass-through", pinOK)
      cover.orderOut(nil)
      prefs.clickThrough = false
      func press(_ tag: Int) async throws -> Bool {
        guard child.isRunning, visibleTitle(w.windowID) != nil else { return false }
        if pins.pinned[w.windowID] == nil { pins.toggle(w, prefs) }
        for _ in 0..<25 {
          try await Task.sleep(for: .milliseconds(100))
          if pins.pinned[w.windowID]?.panel.isVisible == true { break }
        }
        guard let panel = pins.pinned[w.windowID], panel.panel.isVisible else {
          print("not pinned", pins.issue)
          return false
        }
        let middle = CGPoint(x: panel.pictureFrame.midX, y: panel.pictureFrame.midY)
        panel.pointerLocation = { middle }
        panel.updatePassThrough(at: middle)
        try await Task.sleep(for: .milliseconds(440))
        guard let button = panel.view.lights.first(where: { $0.tag == tag }),
          !button.isHidden, button.isEnabled
        else {
          print(
            "hidden or disabled", panel.view.lights.map { ($0.tag, $0.isHidden, $0.isEnabled) },
            panel.pictureFrame)
          return false
        }
        button.performClick(nil)
        try await Task.sleep(for: .milliseconds(460))
        return pins.issue.isEmpty && child.isRunning && visibleTitle(other.windowID) == other.title
      }
      var visible = last.panel.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
      visible.size.height -= PinFrame.end
      pins.toggle(w, prefs)
      for _ in 0..<25 {
        try await Task.sleep(for: .milliseconds(100))
        if pins.pinned[w.windowID]?.panel.isVisible == true { break }
      }
      guard let zoomPanel = pins.pinned[w.windowID]?.panel else { return 11 }
      let zoomCoverage = Coverage(source: w.windowID, panel: zoomPanel.windowNumber)
      let zoom = try await press(2)
      let zoomed =
        zoom && pins.pinned[w.windowID]?.panel.isVisible == true
        && placement.current.map {
          PinGeometry.near($0, PinGeometry.appKit(visible, top: PinGeometry.top))
        } == true
      let back = try await press(2)
      let zoomOK = zoomed && back && placement.current.map { PinGeometry.near($0, handoff) } == true
      let zoomCovered = zoomCoverage.finish("zoom coverage")
      print("green zoom and restore original", zoomOK, "maximized", zoomed)
      let yellow = try await press(1)
      for _ in 0..<28 {
        if visibleTitle(w.windowID) == "DeskPilot · 完成最小化" { break }
        try await Task.sleep(for: .milliseconds(100))
      }
      let yellowOK =
        yellow && pins.pinned.isEmpty && visibleTitle(w.windowID) == "DeskPilot · 完成最小化"
      print("yellow minimized original and fixture restored it", yellowOK)
      try await Task.sleep(for: .milliseconds(500))
      let cancel = try await press(0)
      let declined = cancel && pins.pinned.isEmpty && visibleTitle(w.windowID) == "DeskPilot · 取消关闭"
      let red = try await press(0)
      let redOK = declined && red && pins.pinned.isEmpty && visibleTitle(w.windowID) == nil
      print("source can veto close", declined, "red closed only selected original", redOK)
      let ok =
        idleEdges && hoverEdges && darkEdges && resizedEdges && pinOK && chrome && resized
        && contentRouted && contentKept && lightsOK && routedOverCover && typed
        && covered && raised && normal && redOK && yellowOK && zoomOK && configured && closed
        && exact && dragCovered && zoomCovered
        && restored && !mirror.panel.isVisible && single && live > 0
        && (dragged || !AXIsProcessTrusted())
      print(ok ? "PASS" : "FAIL")
      return ok ? 0 : 1
    } catch {
      print("fixture error", error)
      return 4
    }
  }
}
