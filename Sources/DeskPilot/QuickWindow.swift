import SwiftUI
import QuartzCore

struct QuickPlacement {
  let bounds: CGRect
  let center: CGFloat

  init(visible: CGRect, button: CGRect) {
    // During status item registration AppKit can report the button at (0, 0).
    // Never derive a height from that transient anchor.
    bounds = visible.insetBy(dx: 10, dy: 10)
    center = button.midX
  }


  func entranceX(click: CGFloat, showingDetails: Bool) -> CGFloat {
    let width: CGFloat = showingDetails && bounds.width >= 753 ? 753 : 388
    let right = frame(CGSize(width: width, height: 1)).maxX
    return min(388, max(0, click - (right - 388)))
  }

  func frame(_ size: CGSize) -> CGRect {
    let width = min(bounds.width, ceil(size.width))
    let height = min(bounds.height, ceil(size.height))
    // Keep the controls anchored under the button as the details expand to the left.
    let right = min(bounds.maxX, max(bounds.minX + width, round(center + 194)))
    return CGRect(x: right - width, y: bounds.maxY - height, width: width, height: height)
  }
}

private final class DashboardPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}

enum DashboardTiming {
  static func duration(detail: Bool, closing: Bool) -> Double {
    let opening = detail ? 0.45 : 0.48
    return closing ? opening / 1.25 : opening
  }
}

final class DashboardSelection: ObservableObject {
  enum Closing { case detail, main }
  static let gauges: [Metric] = [.cpu, .gpu, .memory, .disk]
  static let slide = Animation.timingCurve(0.32, 0.05, 0.22, 1, duration: 0.26)

  static func direction(from old: [Metric], to next: [Metric]) -> CGFloat {
    guard let a = old.first, let b = next.first,
          let i = gauges.firstIndex(of: a), let j = gauges.firstIndex(of: b), i != j else { return 0 }
    return j > i ? 1 : -1
  }

  private(set) var previous: [Metric] = []
  private(set) var pageID = 0
  @Published var extras = false
  @Published var editingModules = false
  @Published private(set) var group: [Metric]
  @Published private(set) var closing: Closing?
  private(set) var dismissing = false
  private var finish: (() -> Void)?
  private var generation = 0

  init(_ group: [Metric]) { self.group = group }

  func select(_ next: [Metric]) {
    guard !dismissing else { return }
    if next.isEmpty {
      if !group.isEmpty && closing == nil { retract(.detail) }
    } else {
      generation += 1
      pageID += 1
      previous = closing == nil ? group : []
      closing = nil
      group = next
    }
  }

  func dismiss(completion: @escaping () -> Void) {
    guard !dismissing else { return }
    dismissing = true
    finish = completion
    retract(.main)
  }

  private func retract(_ part: Closing) {
    generation += 1
    let token = generation
    let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let motion = Animation.timingCurve(0.68, 0, 0.67, 0.92, duration: DashboardTiming.duration(detail: part == .detail, closing: true))
    withAnimation(reduced ? .easeOut(duration: 0.08) : motion, completionCriteria: .removed) {
      closing = part
    } completion: { [weak self] in
      DispatchQueue.main.async {
        guard let self, self.generation == token else { return }
        if part == .main {
          self.finish?()
          self.finish = nil
        } else {
          self.previous = []
          self.group = []
          self.closing = nil
        }
      }
    }
  }
}

final class QuickWindow {
  private weak var feed: StatusController?
  private(set) var selection: DashboardSelection?
  private var panel: NSPanel?
  private var local: Any?
  private var global: Any?
  private weak var source: NSStatusBarButton?

  func dismiss() {
    guard let selection, let panel else { return }
    panel.ignoresMouseEvents = true
    selection.dismiss { [weak self, weak panel] in
      guard let self, self.panel === panel else { return }
      self.close()
    }
  }

  func close() {
    if let local { NSEvent.removeMonitor(local) }
    if let global { NSEvent.removeMonitor(global) }
    local = nil
    global = nil
    source = nil
    selection = nil
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
    feed?.setDashboardVisible(false)
    feed = nil
  }

  func toggle(_ button: NSStatusBarButton, model: Model, group: [Metric]) {
    guard let window = button.window else { return }
    var anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
    let pointerScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
    guard let screen = model.smoke ? (panel?.screen ?? window.screen) : (pointerScreen ?? window.screen) else { return }
    if let panel, panel.screen === screen, let selection, !selection.dismissing {
      if !group.isEmpty, selection.group != group {
        source = button
        selection.select(group)
        return
      }
      if source === button || group.isEmpty { dismiss(); return }
    }
    close()
    if !model.smoke {
      feed = model.statusController
      feed?.setDashboardVisible(true)
    }
    let selection = DashboardSelection(group)
    self.selection = selection
    if !screen.frame.intersects(anchor) || anchor.midY < screen.frame.maxY - 60 {
      // The same menu extra may be mirrored onto a secondary menu bar.
      anchor.origin.x = NSEvent.mouseLocation.x - anchor.width / 2
    }
    var visible = screen.visibleFrame
    visible.size.height = min(visible.maxY, screen.frame.maxY - NSStatusBar.system.thickness) - visible.minY
    let placement = QuickPlacement(visible: visible, button: anchor)
    let panel = DashboardPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
    self.panel = panel
    source = button
    panel.level = .popUpMenu
    panel.collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary]
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = true
    panel.animationBehavior = .none
    panel.hidesOnDeactivate = false
    let pointer = NSEvent.mouseLocation
    let click = anchor.contains(pointer) ? pointer.x : anchor.midX
    let root = Quick(model: model, pins: model.pins, monitors: model.monitors,
      dismissQuick: { [weak self] in self?.dismiss() }, available: placement.bounds.size, selection: selection,
      entranceX: placement.entranceX(click: click, showingDetails: true))
      // Resizing a visible NSPanel can present a clipped backing store for a frame.
      // Reserve the gauge column even while it is folded away.
      .frame(minWidth: placement.bounds.width >= 753 ? 753 : nil,
             minHeight: placement.bounds.width >= 753 ? min(720, placement.bounds.height) : nil,
             alignment: .topTrailing)
      // Measure the full stack, including its minimum frame, outside the
      // current panel proposal. Otherwise the initial 720 pt can cap expansion.
      .fixedSize()
      .onGeometryChange(for: CGSize.self, of: { $0.size }) { [weak panel] size in
        let frame = placement.frame(size)
        DispatchQueue.main.async {
          guard let panel, panel.isVisible, frame != panel.frame else { return }
          panel.setFrame(frame, display: true)
          panel.invalidateShadow()
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    // Resolve the intrinsic size before ordering the panel on screen. Keep the
    // controls pinned to the top right while a detail column is being inserted.
    let host = NSHostingView(rootView: root)
    let size = host.fittingSize
    host.sizingOptions = []
    panel.setFrame(placement.frame(size), display: false)
    panel.contentView = host
    host.layoutSubtreeIfNeeded()
    panel.alphaValue = 0
    panel.makeKeyAndOrderFront(nil)
    NSAnimationContext.runAnimationGroup { context in
      context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.08 : 0.22
      context.timingFunction = CAMediaTimingFunction(name: .easeOut)
      panel.animator().alphaValue = 1
    }
    // Interactive tests drive dismissal directly. Desktop clicks elsewhere
    // must not invalidate their test panel.
    guard !model.smoke else { return }
    let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    global = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in self?.dismiss() }
    local = NSEvent.addLocalMonitorForEvents(matching: clicks.union(.keyDown)) { [weak self, weak panel] event in
      if event.type == .keyDown {
        if event.keyCode == 53 { self?.dismiss(); return nil }
      } else if event.window !== panel && event.window?.parent !== panel
                  && event.window !== self?.source?.window && event.window?.level != .statusBar {
        self?.dismiss()
      }
      return event
    }
  }
}

struct GlassColumn<Content: View>: View {
  let width: CGFloat
  let limit: CGFloat
  @ViewBuilder let content: () -> Content

  var body: some View {
    let column = content().frame(width: width).fixedSize(horizontal: false, vertical: true)
    ViewThatFits(in: .vertical) {
      column
      // Keep the native scroll host outside the Metal render pass.
      ScrollView { column }
        .scrollIndicators(.hidden).frame(height: limit)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
          .strokeBorder(.primary.opacity(0.15)).allowsHitTesting(false))
    }
      .frame(width: width).frame(maxHeight: limit, alignment: .top).fixedSize()
  }
}

extension Color {
  static let dashboardNote = Color.primary.opacity(0.9)
}

struct DashboardAction: ButtonStyle {
  @Environment(\.colorScheme) private var scheme
  @State private var hovering = false

  func makeBody(configuration: ButtonStyleConfiguration) -> some View {
    configuration.label.fontWeight(.medium).foregroundStyle(.primary)
      .lineLimit(1).padding(.horizontal, 8).frame(height: 23)
      .background((scheme == .dark ? Color.black : Color.white)
        .opacity(configuration.isPressed ? 0.36 : hovering ? 0.28 : 0.18), in: Capsule())
      .overlay(Capsule().strokeBorder(.primary.opacity(hovering ? 0.35 : 0.15)))
      .contentShape(Capsule()).onHover { hovering = $0 }
  }
}

private struct DashboardCard: ViewModifier {
  @Environment(\.colorScheme) private var scheme
  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    let fill = scheme == .dark ? Color.black.opacity(0.10) : Color.white.opacity(0.34)
    content.padding(14).background(fill, in: shape)
      .overlay(shape.strokeBorder(.primary.opacity(0.15)))
  }
}

extension View {
  func dashboardCard() -> some View {
    modifier(DashboardCard())
  }
}

struct DashboardBar: View {
  let value: Double
  let tint: Color
  var body: some View {
    GeometryReader { geo in
      Capsule().fill(.primary.opacity(0.14))
        .overlay(alignment: .leading) {
          Capsule().fill(tint).frame(width: geo.size.width * min(1, max(0, value / 100)))
        }
    }.frame(height: 5)
  }
}

struct MetricRowPositions: PreferenceKey {
  static let defaultValue: [Metric: CGFloat] = [:]
  static func reduce(value: inout [Metric: CGFloat], nextValue: () -> [Metric: CGFloat]) {
    value.merge(nextValue()) { _, next in next }
  }
}

// Lightweight fallback for builds without the Metal toolchain.
struct DashboardUnfold: GeometryEffect {
  var progress: CGFloat
  let origin: CGPoint
  let detail: Bool
  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  func effectValue(size: CGSize) -> ProjectionTransform {
    let t = min(1, max(0, progress))
    var transform = CATransform3DIdentity
    guard t < 1, size.width > 0, size.height > 0 else { return ProjectionTransform(transform) }
    let start: CGFloat = detail ? 0.12 : 0.06
    let length = start + (1 - start) * t
    let near = start + (1 - start) * t * t
    let far = length + (1 - length) * t * 0.5
    let ratio = near / far
    if detail {
      // Mirror the taper around the trailing edge. The right edge stays
      // next to the controls while the leading edge travels left.
      transform.m14 = (1 / ratio - 1) / size.width
      transform.m11 = length + size.width * transform.m14
      transform.m41 = size.width * (1 - length)
      transform.m22 = far
      transform.m12 = origin.y * transform.m14
      transform.m42 = origin.y * (1 - far)
    } else {
      transform.m22 = length * ratio
      transform.m24 = (ratio - 1) / size.height
      transform.m11 = near
      transform.m21 = origin.x * transform.m24
      transform.m41 = origin.x * (1 - near)
    }
    return ProjectionTransform(transform)
  }
}

struct DashboardLamp: AnimatableModifier {
  @Environment(\.colorScheme) private var scheme
  var progress: CGFloat
  let origin: CGPoint
  let detail: Bool

  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  static let libraryURL: URL? = {
    // XCTest runs outside the signed app. Exercise the exact build under test.
    let host = Bundle.main
    if host.bundleURL.pathExtension != "app",
       ProcessInfo.processInfo.environment["DESKPILOT_WINDOW_TEST"] == "1",
       let path = ProcessInfo.processInfo.environment["DESKPILOT_TEST_APP"] {
      return Bundle(path: path)?.url(forResource: "Dashboard", withExtension: "metallib")
    }
    return host.url(forResource: "Dashboard", withExtension: "metallib")
  }()
  private static let library = libraryURL.map { ShaderLibrary(url: $0) }

  @ViewBuilder func body(content: Content) -> some View {
    let t = min(1, max(0, progress))
    let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    let material: Material = scheme == .dark ? .regular : .thin
    let tint = scheme == .dark
      ? Color(red: 0.045, green: 0.093, blue: 0.19).opacity(0.25)
      : Color.white.opacity(0.56)
    let border = shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.12),
      .white.opacity(0.23)], startPoint: .topLeading, endPoint: .bottomTrailing)).allowsHitTesting(false)
    if let library = Self.library {
      // Keep the material and border in SwiftUI's render pass so their
      // bottom edges move together. The shader samples only the foreground.
      let glass = min(1, max(0, (t - 0.93) / 0.07))
      let base = scheme == .dark ? Color(white: 0.21) : Color(white: 0.96)
      let shader = library.dashboardLamp(.boundingRect, .float(Float(t)),
        .float(Float(detail ? origin.y : origin.x)), .float(detail ? 1 : 0))
      content
        .background(tint.opacity(1 - glass), in: shape)
        .background(base.opacity(1 - glass), in: shape)
        .overlay(border.opacity(1 - glass))
        // Keep the layer alive across the handoff. Recreating it on the
        // first closing frame can briefly show only the AppKit backdrop.
        .layerEffect(shader, maxSampleOffset: CGSize(width: 400, height: 900))
        .clipShape(shape)
        .background(shape.fill(material).overlay(shape.fill(tint)).opacity(glass))
        .overlay(border.opacity(glass))
        .opacity(min(1, t * 8))
    } else {
      content.clipShape(shape).background(tint, in: shape)
        .background(material, in: shape).overlay(border)
        .modifier(DashboardUnfold(progress: t, origin: origin, detail: detail))
        .opacity(t)
    }
  }
}

struct DashboardEntrance: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var shown = false
  let origin: CGPoint
  let closing: Bool
  var detail = false
  var staged = false
  let limit: CGFloat

  func body(content: Content) -> some View {
    let visible = shown && !closing
    let motion = Animation.timingCurve(0.33, 0.08, 0.32, 1, duration: DashboardTiming.duration(detail: detail, closing: false))
    GlassColumn(width: detail ? MetricStrip.width : 388, limit: limit) {
      content
        .modifier(DashboardLamp(progress: visible || reduceMotion ? 1 : 0, origin: origin, detail: detail))
        .opacity(reduceMotion && !visible ? 0 : 1)
    }
      .transaction { transaction in
        if detail && closing && !reduceMotion && transaction.animation != nil {
          transaction.animation = .timingCurve(0.68, 0, 0.67, 0.92,
            duration: DashboardTiming.duration(detail: true, closing: true))
        }
      }
      .animation(reduceMotion ? .easeOut(duration: 0.08) : motion, value: shown)
      .task(id: closing) {
        guard !closing, !shown else { return }
        // Let the newly widened hosting view finish layout before revealing the detail.
        if detail && !reduceMotion {
          try? await Task.sleep(for: .milliseconds(staged ? 210 : 24))
        }
        guard !Task.isCancelled else { return }
        shown = true
      }
  }
}
