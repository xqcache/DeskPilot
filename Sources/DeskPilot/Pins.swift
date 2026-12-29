import AVFoundation
import AppKit
import ScreenCaptureKit

final class Mirror: NSObject, SCStreamOutput, SCStreamDelegate, NSWindowDelegate {
  let panel: PinPanel
  let source: SCWindow
  private let position: PinPlacement
  private var video: CALayer { view.video }
  var pictureFrame: CGRect { PinFrame.picture(panel.frame) }
  private var stream: SCStream?
  private var watching: Timer?
  private var parked = false
  private var beforeZoom: CGRect?
  private static let transparent = CGColor.clear
  private var geometryWork: DispatchWorkItem?
  private var queuedResize: (target: CGRect, edge: PinBorder, verified: AXUIElement?)?
  private lazy var panelPlacement = PinPlacement(id: CGWindowID(panel.windowNumber), pid: getpid())
  let view = PinnedSurface()
  var pointerLocation: () -> CGPoint = { NSEvent.mouseLocation }
  private var passTimer: Timer?
  private var through = false
  private var enteredContent = false
  private var repark = false
  private var configuration: SCStreamConfiguration?
  private var pixelScale: CGFloat = 1
  private var refreshSize: DispatchWorkItem?
  private var cornerSampling = PinCorners.Sampling()
  private var sourceSize: CGSize = .zero
  private var firstFrame = false
  private let phone: Bool
  private var rotation = PinRotation()
  private var useNativePhone = false
  private var animation = PinRotation.Animation()
  private var awaitingFrame: CGRect?
  private var requestedAt: TimeInterval = 0
  private var paddedEnvelope = false
  private(set) var samples = 0
  var independent: Bool { parked }
  private var timeout: DispatchWorkItem?
  var closed: (() -> Void)?
  var issue: ((String) -> Void)?
  var denied: ((Error) -> Void)?
  var title: String { panel.title }
  init(_ source: SCWindow) {
    self.source = source
    phone = source.owningApplication?.bundleIdentifier == "com.apple.ScreenContinuity"
    position = PinPlacement(id: source.windowID, pid: source.owningApplication?.processID ?? -1)
    let frame = PinGeometry.appKit(source.frame, top: PinGeometry.top)
    panel = PinPanel(
      contentRect: PinFrame.outer(frame),
      styleMask: [.borderless, .nonactivatingPanel, .closable, .miniaturizable], backing: .buffered,
      defer: false)
    super.init()
    panel.followSystemAppearance()
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.level = .floating
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.title =
      source.title?.trimmed.isEmpty == false
      ? source.title! : source.owningApplication?.applicationName ?? L("置顶")
    panel.minSize =
      PinFrame.outer(
        CGRect(x: 0, y: 0, width: min(144, frame.width), height: min(90, frame.height))
      ).size
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.animationBehavior = .none
    panel.delegate = self
    view.frame = CGRect(origin: .zero, size: panel.frame.size)
    view.autoresizingMask = [.width, .height]
    panel.contentView = view
    view.install(title: panel.title, phone: phone)
    view.pointerChanged = { [weak self] point in self?.updatePassThrough(at: point) }
    view.frameRequested = { [weak self] rect, edge in
      guard let self else { return }
      self.beforeZoom = nil
      self.requestFrame(PinGeometry.appKit(rect, top: PinGeometry.top), edge: edge)
    }
    view.controlPressed = { [weak self] kind in self?.operateSource(kind) }
    panel.routeMouse = { [weak self] in self?.routeMouse($0) ?? false }
    panel.acceptsMouseMovedEvents = true
    panel.setFrame(PinFrame.outer(frame), display: false)
  }
  @MainActor func start(_ window: SCWindow) async throws {
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let config = SCStreamConfiguration()
    let scale = CGFloat(filter.pointPixelScale)
    pixelScale = scale
    configuration = config
    sourceSize = window.frame.size
    config.width = max(2, Int((window.frame.width * scale).rounded()))
    config.height = max(2, Int((window.frame.height * scale).rounded()))
    // Keep the original per-pixel alpha, including the system's continuous corners.
    config.pixelFormat = kCVPixelFormatType_32BGRA
    // Prefer an unpadded surface. Still crop each frame using its metadata
    // because the stream can deliver the old surface size during a resize.
    config.scalesToFit = true
    config.preservesAspectRatio = phone
    config.shouldBeOpaque = false
    config.backgroundColor = Self.transparent
    config.ignoreShadowsSingleWindow = true
    config.ignoreGlobalClipSingleWindow = true
    config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
    config.showsCursor = false
    config.capturesAudio = false
    config.queueDepth = 3
    let stream = SCStream(filter: filter, configuration: config, delegate: self)
    self.stream = stream
    try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
    try await stream.startCapture()
    if self.stream == nil {
      try? await stream.stopCapture()
      return
    }
    if !firstFrame {
      let timeout = DispatchWorkItem { [weak self] in
        guard let self, !self.firstFrame, self.stream != nil else { return }
        self.issue?(L("没有收到窗口画面，已取消置顶。"))
        self.end()
      }
      self.timeout = timeout
      DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: timeout)
    }
  }
  func stream(
    _ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard stream === self.stream, type == .screen, buffer.isValid,
      let image = buffer.imageBuffer,
      let surface = CVPixelBufferGetIOSurface(image)?.takeUnretainedValue()
    else { return }
    let info =
      (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
      as? [[SCStreamFrameInfo: Any]])?.first
    if let raw = info?[.status] as? Int, raw != SCFrameStatus.complete.rawValue {
      return
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    samples += 1
    let size = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
    let content = (info?[.contentRect] as? NSDictionary).flatMap {
      CGRect(dictionaryRepresentation: $0)
    }
    let scale = (info?[.scaleFactor] as? NSNumber).map { CGFloat($0.doubleValue) } ?? pixelScale
    let crop = PinFrame.contentsRect(content, pixels: size, scale: scale)
    if (phone || rotation.candidate != nil) && firstFrame && !view.dragging && geometryWork == nil {
      let unstable = crop != PinFrame.full || PinRotation.inTransition(image)
      if let target = awaitingFrame, PinRotation.isEnvelope(target.size),
        PinRotation.matches(size, target: target.size, scale: pixelScale)
      {
        // A matching surface with empty margins is still a rotation canvas.
        // Keep the previous frame even if the regular stream timeout elapses.
        paddedEnvelope = unstable
      }
      if animation.hold(unstable: unstable, at: CACurrentMediaTime()) || (awaitingFrame != nil && paddedEnvelope) {
        cornerSampling = PinCorners.Sampling()
        if phone { showPhone(native: nativeRotation, rotating: true) }
        CATransaction.commit()
        return
      }
      if let target = awaitingFrame {
        guard PinRotation.matches(size, target: target.size, scale: pixelScale), crop == PinFrame.full
        else { CATransaction.commit(); return }
        // WindowServer can advance again between the geometry poll and
        // delivery of the matching surface. Never present a stale target.
        guard position.current?.size == target.size else { CATransaction.commit(); return }
        finishRotation(target)
      } else if rotation.candidate != nil {
        CATransaction.commit()
        return
      }
    }
    video.contentsRect = crop
    if crop == PinFrame.full, cornerSampling.needsMeasurement(size, phone: phone, at: CACurrentMediaTime()) {
      view.updateCorners(.measure(image, scale: pixelScale, phone: phone))
    }
    video.contents = surface
    CATransaction.commit()
    if !firstFrame {
      firstFrame = true
      timeout?.cancel()
      let original = position.current ?? source.frame
      if phone && (PinRotation.isEnvelope(original.size) || PinRotation.isEnvelope(size)) {
        // Pinning during a turn must not expose the initial square surface.
        showPhone(native: true, rotating: true)
      } else {
        syncPanel(original)
      }
      panel.orderFrontRegardless()
      parked = position.park()
      if !parked && !AXIsProcessTrusted() { issue?(L("开启辅助功能后可同步移动和调整原窗口大小。")) }
      updatePassThrough()
      watching = Timer.scheduledTimer(withTimeInterval: parked && !phone ? 0.25 : 0.08, repeats: true) {
        [weak self] _ in
        self?.checkSource()
      }
    }
  }
  func setPassThrough(_ enabled: Bool) {
    guard through != enabled else { return }
    through = enabled
    openingGesture.removeAll()
    waitingForInput = false
    forwardingButton = nil
    if firstFrame { updatePassThrough() }
  }

  // Only hand input to the real window at its native coordinates. An ignored
  // panel no longer receives tracking events, so poll until the pointer leaves.
  private func updatePointerTimer(_ needed: Bool) {
    if !needed {
      passTimer?.invalidate()
      passTimer = nil
    } else if passTimer == nil {
      let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
        self?.updatePassThrough()
      }
      passTimer = timer
      RunLoop.main.add(timer, forMode: .common)
    }
  }

  private func sourceBelow(_ point: CGPoint) -> Bool {
    NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: panel.windowNumber)
      == Int(source.windowID)
  }

  // Some apps acknowledge AXRaise but stay behind the active application.
  // Activate only on an explicit gesture. Keep its initial events together
  // while WindowServer commits the new order, then use native input again.
  private var openingGesture = [(event: CGEvent, point: CGPoint)]()
  private var waitingForInput = false
  private var forwardingButton: Int?
  private func routeMouse(_ event: NSEvent) -> Bool {
    let begins: Bool
    switch event.type {
    case .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel: begins = true
    case .leftMouseUp, .rightMouseUp, .otherMouseUp,
         .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: begins = false
    default: return false
    }
    guard firstFrame, !through, !view.dragging, geometryWork == nil, rotation.candidate == nil else { return false }
    let scroll = event.type == .scrollWheel
    if begins {
      guard view.picture.contains(event.locationInWindow),
        PinBorder.hit(event.locationInWindow, in: view.picture, chrome: view.chrome).isEmpty
      else { return false }
      let point = panel.convertPoint(toScreen: event.locationInWindow)
      if !waitingForInput && !sourceBelow(point) {
        do {
          let window = try position.sourceWindow()
          if parked {
            position.unpin(at: PinGeometry.appKit(pictureFrame, top: PinGeometry.top))
            parked = false
            repark = true
          } else {
            position.raise(window, activate: true)
          }
        } catch {
          issue?(error.localizedDescription)
          return true
        }
      }
      enteredContent = true
      if !scroll { forwardingButton = event.buttonNumber }
    } else {
      guard forwardingButton == event.buttonNumber else { return false }
      if [.leftMouseUp, .rightMouseUp, .otherMouseUp].contains(event.type) { forwardingButton = nil }
    }
    let screen = panel.convertPoint(toScreen: event.locationInWindow)
    // postToPid addresses mouse positions from the target window's top-left.
    // A foreign NSWindow is unavailable to the local AppKit conversion, which
    // otherwise flips Y about the desktop instead of the target window.
    let local = CGPoint(x: screen.x - pictureFrame.minX, y: pictureFrame.maxY - screen.y)
    let copy: CGEvent
    if scroll {
      guard let wheel = event.cgEvent?.copy() else { return true }
      copy = wheel
      copy.location = local
    } else {
      // A plain CGEvent has no target NSWindow. Rebuild the AppKit event in
      // source-local coordinates so the panel's window number is never reused.
      let location = CGPoint(x: local.x, y: PinGeometry.top - local.y)
      guard let mouse = NSEvent.mouseEvent(with: event.type, location: location,
        modifierFlags: event.modifierFlags, timestamp: event.timestamp,
        windowNumber: Int(source.windowID), context: nil, eventNumber: event.eventNumber,
        clickCount: event.clickCount, pressure: event.pressure)?.cgEvent?.copy() else { return true }
      // Setting CGEvent.location would discard the AppKit window-local point.
      copy = mouse
    }
    openingGesture.append((copy, screen))
    if !waitingForInput { deliverGesture(attempt: 0) }
    return true
  }

  private func deliverGesture(attempt: Int) {
    guard firstFrame, !through, let first = openingGesture.first else { return }
    let point = first.point
    if !sourceBelow(point) && attempt < 28 {
      waitingForInput = true
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(10)) { [weak self] in
        self?.deliverGesture(attempt: attempt + 1)
      }
      return
    }
    waitingForInput = false
    defer { openingGesture.removeAll() }
    guard sourceBelow(point), let frame = position.current,
      PinGeometry.near(frame, PinGeometry.appKit(pictureFrame, top: PinGeometry.top))
    else { return }
    if CommandLine.arguments.contains("--check-pin") {
      print("deliver to original", openingGesture.count, "at", point, "attempt", attempt)
    }
    if forwardingButton == nil { panel.ignoresMouseEvents = true }
    for (event, _) in openingGesture {
      event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(source.windowID))
      event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent,
        value: Int64(source.windowID))
      event.postToPid(position.pid)
    }
  }

  func updatePassThrough(at screenPoint: CGPoint? = nil) {
    guard firstFrame else { return }
    let point = screenPoint ?? pointerLocation()
    let p = panel.convertPoint(fromScreen: point)
    if view.isHidden {
      panel.ignoresMouseEvents = true
      updatePointerTimer(false)
      return
    }
    let edge = PinBorder.hit(p, in: view.picture, chrome: view.chrome)
    let inside = !edge.isEmpty || view.chrome.outline.contains(p) || view.picture.contains(p)
    view.hover(inside)
    view.updateLights(at: p)
    let content = !view.dragging && geometryWork == nil && rotation.candidate == nil
      && view.picture.contains(p) && edge.isEmpty
    let interact = content && !through
    // If focus changes under a stationary cursor, stop passing clicks through.
    // Allow the next real pointer movement to bring the source back, without
    // continually raising it over an app the user switched to via Command-Tab.
    if interact && enteredContent && screenPoint != nil && !panel.ignoresMouseEvents {
      enteredContent = false
    }
    if interact && !enteredContent && NSEvent.pressedMouseButtons == 0 {
      // Don't raise a covered mirror when another panel or menu is on top.
      let hit = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
      if hit == panel.windowNumber || ((useNativePhone || panel.ignoresMouseEvents) && hit == Int(source.windowID)) {
        enteredContent = true
        if parked {
          position.unpin(at: PinGeometry.appKit(pictureFrame, top: PinGeometry.top), activate: false)
          parked = false
          repark = true
        } else if !sourceBelow(point), let window = try? position.sourceWindow() {
          position.raise(window, activate: false)
        }
      }
    } else if !interact && NSEvent.pressedMouseButtons == 0 {
      enteredContent = false
      if repark && NSRunningApplication(processIdentifier: position.pid)?.isActive != true {
        repark = false
        parked = position.park()
      }
    }
    let pass = !view.dragging && !waitingForInput && forwardingButton == nil && (
      (content && (through || (enteredContent && sourceBelow(point))))
        || (!inside && view.bounds.contains(p)))
    if panel.ignoresMouseEvents != pass { panel.ignoresMouseEvents = pass }
    let onRim = inside && !pass && !edge.isEmpty
    let front = onRim && NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == panel.windowNumber
    let resizing = view.updateCursor(at: p, ownsPointer: view.dragging || front)
    updatePointerTimer(pass || enteredContent || resizing || onRim)
  }
  private func displayFrame(_ frame: CGRect) {
    let next = PinGeometry.appKit(frame, top: PinGeometry.top)
    guard pictureFrame != next else { return }
    panel.setFrame(PinFrame.outer(next), display: true)
    view.layoutSubtreeIfNeeded()
    view.updatePlacement()
  }
  // Let the actual phone draw whenever it is directly behind the frame.
  // Displaying its capture as well would replay the same animation with
  // a delay, especially at non-unit opacity or across an orientation change.
  private var nativeRotation: Bool {
    !parked && (useNativePhone || NSWorkspace.shared.frontmostApplication?.processIdentifier == position.pid)
  }

  private func showPhone(native: Bool, rotating: Bool) {
    let hidden = rotating && (native || PinRotation.isEnvelope(pictureFrame.size))
    guard useNativePhone != native || view.isHidden != hidden else { return }
    useNativePhone = native
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    video.isHidden = native
    view.isHidden = hidden
    panel.hasShadow = !native
    if hidden {
      view.updateCursor(at: .zero, ownsPointer: false)
      panel.ignoresMouseEvents = true
    }
    CATransaction.commit()
  }

  private func phoneExposed() -> Bool {
    let r = pictureFrame
    let inset = min(60, min(r.width, r.height) / 4)
    let inner = r.insetBy(dx: inset, dy: inset)
    return sourceBelow(CGPoint(x: r.midX, y: r.midY))
      && sourceBelow(CGPoint(x: inner.minX, y: inner.minY))
      && sourceBelow(CGPoint(x: inner.maxX, y: inner.minY))
      && sourceBelow(CGPoint(x: inner.minX, y: inner.maxY))
      && sourceBelow(CGPoint(x: inner.maxX, y: inner.maxY))
  }

  private func finishRotation(_ frame: CGRect) {
    rotation = PinRotation()
    awaitingFrame = nil
    cornerSampling = PinCorners.Sampling()
    displayFrame(frame)
  }

  private func followRotation(_ frame: CGRect, parkedOffscreen: Bool) {
    let now = CACurrentMediaTime()
    let ready = rotation.ready(frame.size, current: pictureFrame.size, at: now, phone: phone)
    if phone {
      let rotating = frame.size != pictureFrame.size || animation.active(at: now)
      if PinRotation.isEnvelope(frame.size) || PinRotation.isEnvelope(pictureFrame.size) {
        showPhone(native: !parkedOffscreen, rotating: true)
      } else if parkedOffscreen {
        showPhone(native: false, rotating: false)
      } else if rotating {
        showPhone(native: nativeRotation, rotating: true)
      } else {
        showPhone(native: phoneExposed(), rotating: false)
      }
    }
    let target: CGRect
    if parkedOffscreen {
      let visible = panel.screen?.visibleFrame ?? pictureFrame
      let centered = PinRotation.centered(frame.size, around: pictureFrame, visible: visible)
      target = PinGeometry.appKit(centered, top: PinGeometry.top)
    } else {
      target = frame
    }
    guard ready else {
      awaitingFrame = nil
      return
    }
    if frame.size == pictureFrame.size {
      awaitingFrame = nil
      if !parkedOffscreen || sourceSize != frame.size { syncPanel(target) }
      return
    }
    if awaitingFrame?.size == frame.size {
      awaitingFrame = target
      // Some apps settle on a square with permanent transparent margins.
      // Allow a long turn, but restore input even if no more frames arrive.
      let timeout: TimeInterval = paddedEnvelope ? 4 : 0.8
      if now - requestedAt > timeout { finishRotation(target) }
      return
    }
    awaitingFrame = target
    requestedAt = now
    paddedEnvelope = false
    sourceSize = frame.size
    refreshSize?.cancel()
    configureCapture()
  }

  private func configureCapture() {
    guard let stream, let config = configuration else { return }
    config.width = max(2, Int((sourceSize.width * pixelScale).rounded()))
    config.height = max(2, Int((sourceSize.height * pixelScale).rounded()))
    stream.updateConfiguration(config, completionHandler: nil)
  }

  private func syncPanel(_ frame: CGRect) {
    displayFrame(frame)
    guard sourceSize != frame.size else { return }
    sourceSize = frame.size
    refreshSize?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.configureCapture()
    }
    refreshSize = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
  }
  // An AX setter returning success does not imply that the new frame has
  // reached WindowServer. Wait without blocking AppKit. Coalesce new drag
  // events until both windows have committed the previous operation.
  private func afterCommit(_ work: @escaping (Mirror) -> Void) {
    let job = DispatchWorkItem { [weak self] in
      guard let self, self.firstFrame else { return }
      self.geometryWork = nil
      work(self)
    }
    geometryWork = job
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(3), execute: job)
  }

  private func requestFrame(_ target: CGRect, edge: PinBorder, verified: AXUIElement? = nil) {
    guard firstFrame, stream != nil, panel.isVisible else { return }
    if phone { showPhone(native: false, rotating: false) }
    if rotation.candidate != nil {
      rotation = PinRotation()
      awaitingFrame = nil
    }
    if geometryWork != nil {
      queuedResize = (target, edge, verified)
      return
    }
    if parked {
      let size = position.resizeParked(target.size) ?? target.size
      syncPanel(
        CGRect(
          origin: PinGeometry.anchoredOrigin(target: target, actual: size, edge: edge), size: size))
      return
    }
    guard let current = position.current else { return }
    guard AXIsProcessTrusted() else { return }
    if edge.isEmpty && verified == nil {
      syncPanel(position.follow(target, edge: edge) ?? current)
      return
    }
    // Keep the previous bounds covered on contraction and cover growth
    // BEFORE moving the original. Mixed-axis corner drags require both.
    let cover = current.union(target)
    displayFrame(cover)
    CATransaction.flush()
    applyResize(target, edge: edge, verified: verified, attempt: 0)
  }
  private func applyResize(_ target: CGRect, edge: PinBorder, verified: AXUIElement?, attempt: Int)
  {
    guard let current = position.current else { return }
    guard let bounds = panelPlacement.current,
      PinFrame.picture(bounds).insetBy(dx: -0.5, dy: -0.5).contains(target.union(current))
    else {
      if attempt < 24 {
        afterCommit { $0.applyResize(target, edge: edge, verified: verified, attempt: attempt + 1) }
      } else {
        finishResize(current)
      }
      return
    }
    guard let result = position.follow(target, edge: edge, verified: verified) else {
      finishResize(current)
      if verified != nil { issue?(L("原窗口不支持调整大小。")) }
      return
    }
    settleResize(result, attempt: 0)
  }
  private func settleResize(_ accepted: CGRect, attempt: Int) {
    guard let current = position.current else { return }
    if !PinGeometry.near(accepted, current), attempt < 24 {
      afterCommit { $0.settleResize(accepted, attempt: attempt + 1) }
      return
    }
    finishResize(current)
  }
  private func finishResize(_ current: CGRect) {
    if let next = queuedResize {
      queuedResize = nil
      requestFrame(next.target, edge: next.edge, verified: next.verified)
    } else {
      syncPanel(current)
    }
  }
  private func checkSource() {
    if passTimer == nil && !panel.isMiniaturized { updatePassThrough() }
    guard !view.dragging, !panel.inLiveResize, geometryWork == nil else { return }
    guard let frame = position.current else {
      end()
      return
    }
    let visible = PinGeometry.overlaps(frame, displays: PinGeometry.displays)
    let turning = rotation.candidate != nil || PinRotation.mayRotate(from: pictureFrame.size, to: frame.size)
    if (phone || turning) && (visible || parked) {
      if parked && visible {
        position.unpin(at: frame, activate: false)
        parked = false
      }
      followRotation(frame, parkedOffscreen: !visible)
      return
    }
    guard visible else { return }
    if parked {
      position.restore()
      parked = false
      if let restored = position.current { syncPanel(restored) }
    } else {
      syncPanel(frame)
    }
  }
  func stream(_ stream: SCStream, didStopWithError error: Error) {
    DispatchQueue.main.async { [weak self] in
      guard let self, self.stream === stream else { return }
      if Pins.isCaptureDenial(error) { self.denied?(error) }
      self.end()
    }
  }
  private func operateSource(_ kind: NSWindow.ButtonType) {
    guard firstFrame, stream != nil, panel.isVisible else { return }
    do {
      let window = try position.sourceWindow()
      let target = PinGeometry.appKit(pictureFrame, top: PinGeometry.top)
      if kind == .zoomButton {
        guard position.supportsResizing(window) else { throw Issue(L("原窗口不支持调整大小。")) }
        guard var visible = panel.screen?.visibleFrame else { return }
        // Reserve room for the hover controls so Restore remains reachable.
        visible.size.height -= PinFrame.end
        let destination = beforeZoom ?? PinGeometry.appKit(visible, top: PinGeometry.top)
        beforeZoom = beforeZoom == nil ? target : nil
        requestFrame(destination, edge: [], verified: window)
        return
      }
      guard kind == .closeButton || kind == .miniaturizeButton else { return }
      let action: PinWindowAction = kind == .closeButton ? .close : .minimize
      // Closing the mirror releases it. Retain only the verified target and
      // the inline error handler while the original window becomes active.
      panel.close()
      Task { @MainActor [position, issue] in
        do {
          try await position.perform(action, on: window)
        } catch is CancellationError {
          return
        } catch {
          issue?(error.localizedDescription)
          if CommandLine.arguments.contains("--check-pin") { print("window action failed", error) }
        }
      }
    } catch {
      issue?(error.localizedDescription)
      if CommandLine.arguments.contains("--check-pin") {
        print("window action failed", error)
        return
      }
      let alert = NSAlert()
      alert.messageText = L("无法操作原窗口")
      alert.informativeText = error.localizedDescription
      alert.runModal()
    }
  }
  func windowWillClose(_ notification: Notification) {
    stop(reveal: true)
    closed?()
  }
  private func end() {
    stop()
    closed?()
  }
  func stop(reveal: Bool = false, activate: Bool = true) {
    let show = reveal && firstFrame && stream != nil
    firstFrame = false
    geometryWork?.cancel()
    geometryWork = nil
    queuedResize = nil
    view.stop()
    passTimer?.invalidate()
    passTimer = nil
    refreshSize?.cancel()
    timeout?.cancel()
    watching?.invalidate()
    watching = nil
    stream?.stopCapture(completionHandler: nil)
    stream = nil
    if show {
      position.unpin(at: PinGeometry.appKit(pictureFrame, top: PinGeometry.top), activate: activate)
    } else {
      position.restore()
    }
    panel.orderOut(nil)
    video.contents = nil
  }
}

final class Pins: ObservableObject {
  var paused = false
  @Published var windows: [SCWindow] = []
  @Published var pinned = [CGWindowID: Mirror]()
  @Published var issue = ""
  @Published private(set) var captureDenied = false
  private var epoch = 0
  private var refreshID = 0
  static func isCaptureDenial(_ error: Error) -> Bool {
    let ns = error as NSError
    return ns.domain == SCStreamErrorDomain && ns.code == SCStreamError.Code.userDeclined.rawValue
  }
  func captureFailed(_ error: Error) {
    guard Self.isCaptureDenial(error) else {
      issue = error.localizedDescription
      return
    }
    refreshID += 1
    captureDenied = true
    windows = []
    issue = L("系统未允许捕捉窗口。请检查屏幕录制权限，若已开启请退出并重新打开 DeskPilot。")
  }
  func captureSucceeded() {
    captureDenied = false
    issue = ""
  }
  let picker = WindowPicker()

  func select(_ target: PickTarget, _ prefs: Preferences) {
    guard !paused, prefs.pin else { return }
    if target.unpin {
      pinned.removeValue(forKey: target.source)?.stop(reveal: true)
      return
    }
    guard CGPreflightScreenCaptureAccess() else {
      issue = L("请在权限管理中允许录屏。")
      return
    }
    let token = epoch
    Task { @MainActor in
      do {
        let content = try await SCShareableContent.excludingDesktopWindows(
          true, onScreenWindowsOnly: true)
        guard token == epoch, pinned[target.source] == nil else { return }
        guard
          let window = content.windows.first(where: {
            $0.windowID == target.source && $0.owningApplication?.processID == target.pid
              && $0.windowLayer == 0 && $0.frame.width > 40 && $0.frame.height > 40
          })
        else {
          issue = L("所选窗口已关闭或无法置顶，请重新点选。")
          return
        }
        issue = ""
        toggle(window, prefs)
      } catch {
        if token == epoch { captureFailed(error) }
      }
    }
  }
  func mirrorWindows() -> [CGWindowID: CGWindowID] {
    var result = [CGWindowID: CGWindowID]()
    for (id, mirror) in pinned where mirror.panel.isVisible {
      if let number = CGWindowID(exactly: mirror.panel.windowNumber) { result[number] = id }
    }
    return result
  }
  func top(_ pid: pid_t, _ prefs: Preferences) {
    guard !paused else { return }
    let token = epoch
    let ids =
      (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []).compactMap { d -> CGWindowID? in
        guard d[kCGWindowOwnerPID as String] as? pid_t == pid,
          d[kCGWindowLayer as String] as? Int == 0
        else { return nil }
        return d[kCGWindowNumber as String] as? CGWindowID
      }
    Task { @MainActor in
      do {
        let content = try await SCShareableContent.excludingDesktopWindows(
          true, onScreenWindowsOnly: true)
        guard token == epoch else { return }
        let options = content.windows.filter {
          $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.frame.width > 40
            && $0.frame.height > 40
        }
        if let w = ids.compactMap({ id in options.first { $0.windowID == id } }).first
          ?? options.first
        {
          toggle(w, prefs)
        } else {
          issue = L("当前应用没有可置顶的窗口。")
        }
      } catch { if token == epoch { captureFailed(error) } }
    }
  }
  func refresh() {
    guard !paused else { return }
    refreshID += 1
    let request = refreshID
    guard CGPreflightScreenCaptureAccess() else {
      issue = L("请在权限管理中允许录屏。")
      windows = []
      return
    }
    let token = epoch
    Task { @MainActor in
      do {
        let content = try await SCShareableContent.excludingDesktopWindows(
          true, onScreenWindowsOnly: true)
        guard token == epoch, request == refreshID else { return }
        let visible = content.windows.filter {
          $0.windowLayer == 0 && $0.frame.width > 40 && $0.frame.height > 40
            && $0.owningApplication != nil && $0.owningApplication?.processID != getpid()
        }
        let ids = Set(visible.map(\.windowID))
        windows = visible + pinned.values.map(\.source).filter { !ids.contains($0.windowID) }
        captureSucceeded()
      } catch { if token == epoch, request == refreshID { captureFailed(error) } }
    }
  }
  func toggle(_ w: SCWindow, _ prefs: Preferences) {
    guard !paused else { return }
    let id = w.windowID
    if let pin = pinned.removeValue(forKey: id) {
      pin.stop(reveal: true)
      return
    }
    guard prefs.pin else { return }
    issue = ""
    let pin = Mirror(w)
    pin.denied = { [weak self] error in self?.captureFailed(error) }
    pin.issue = { [weak self] message in self?.issue = message }
    pin.closed = { [weak self, weak pin] in
      if self?.pinned[id] === pin { self?.pinned[id] = nil }
    }
    pinned[id] = pin
    update(prefs)
    Task { @MainActor in
      do {
        guard pinned[id] === pin else { return }
        try await pin.start(w)
      } catch {
        if pinned[id] === pin {
          pinned[id] = nil
          captureFailed(error)
        }
        pin.stop()
      }
    }
  }
  func update(_ prefs: Preferences) {
    for pin in pinned.values {
      pin.setPassThrough(prefs.clickThrough)
      pin.panel.alphaValue = prefs.opacity
    }
  }
  func stop(reveal: Bool = false) {
    picker.cancel()
    epoch += 1
    windows = []
    let order = NSApp.orderedWindows.map(\.windowNumber)
    let ordered = pinned.values.sorted {
      (order.firstIndex(of: $0.panel.windowNumber) ?? Int.max)
        > (order.firstIndex(of: $1.panel.windowNumber) ?? Int.max)
    }
    for pin in ordered { pin.stop(reveal: reveal, activate: pin === ordered.last) }
    pinned.removeAll()
  }
}
