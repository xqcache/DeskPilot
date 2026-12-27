import SwiftUI

struct MouseTarget: Equatable {
  var pid: pid_t = 0, number: CGWindowID = 0, app = ""
  static func at(_ point: CGPoint, fresh: Bool = false) -> Self {
    if fresh { AppResolver.resetCache() }
    guard
      let w = AppResolver.listWithCache().first(where: {
        $0.layer == 0 && $0.bounds.contains(point)
      })
    else { return Self() }
    return Self(pid: w.pid, number: w.number, app: AppResolver.bundleIdentifier(of: w.pid) ?? "")
  }
  // Target identity is captured on down. Perform AX work outside the tap.
  @MainActor func focus() async -> Bool {
    guard pid > 1, number > 0 else { return false }
    if pid == getpid() {
      // Avoid a synchronous accessibility request to our own main thread.
      return app == Bundle.main.bundleIdentifier && NSApp.isActive
        && NSApp.keyWindow?.windowNumber == Int(number)
    }
    guard let running = NSRunningApplication(processIdentifier: pid), running.bundleIdentifier == app
    else { return false }
    let placement = WindowTarget(id: number, pid: pid)
    guard let window = try? placement.sourceWindow() else { return false }
    let ax = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(ax, 0.1)
    func confirmed() -> Bool {
      running.isActive && !running.isTerminated
        && Accessibility.child(ax, kAXFocusedWindowAttribute) == window
    }
    if confirmed() { return true }
    placement.raise(window, activate: true)
    for _ in 0..<8 {
      try? await Task.sleep(nanoseconds: 20_000_000)
      if confirmed() { return true }
    }
    return false
  }
}
struct DirectionPad: View {
  var profile: MouseProfile
  var selected: Int?
  var choose: (Int) -> Void
  var body: some View {
    ZStack {
      Circle().fill(Color.soft.opacity(0.6)).frame(width: 194, height: 194)
      ForEach(0..<8, id: \.self) { i in
        let angle = Double(i) * Double.pi / 4
        let chosen = i == selected
        Button {
          choose(i)
        } label: {
          Image(systemName: MouseKey.arrows[i]).font(.system(size: 19, weight: .semibold))
            .foregroundStyle(
              chosen ? .white : profile.actions["g\(i)"] == nil ? Color.secondary : Color.action
            )
            .frame(width: 43, height: 43).background(
              chosen ? Color.action : Color.paper, in: Circle()
            )
            .overlay(Circle().stroke(Color.strokeLine)).shadow(
              color: .black.opacity(0.07), radius: 3)
        }.buttonStyle(.plain).offset(x: sin(angle) * 100, y: -cos(angle) * 100).help(
          MouseKey.directions[i])
      }
      Text(selected.map { profile.actions["g\($0)"]?.title ?? L("未设置") } ?? L("移动鼠标"))
        .font(.headline).lineLimit(2).multilineTextAlignment(.center).frame(width: 94)
    }.frame(width: 258, height: 258)
  }
}
final class GestureHUD {
  private var panel: NSPanel?
  func show(_ p: MouseProfile, _ selected: Int?) {
    let w =
      panel
      ?? NSPanel(
        contentRect: CGRect(x: 0, y: 0, width: 298, height: 324),
        styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    if panel == nil {
      w.isOpaque = false
      w.backgroundColor = .clear
      w.level = .statusBar
      w.ignoresMouseEvents = true
      w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
      w.hidesOnDeactivate = false
      w.isReleasedWhenClosed = false
      panel = w
    }
    w.contentView = NSHostingView(
      rootView: VStack(spacing: 10) {
        DirectionPad(profile: p, selected: selected, choose: { _ in })
        Text(L("松开执行   ·   Esc 取消")).font(.callout)
      }.frame(width: 298, height: 324).background(
        .regularMaterial, in: RoundedRectangle(cornerRadius: 32)
      ).environment(\.colorScheme, .dark))
    if !w.isVisible {
      let point = NSEvent.mouseLocation
      if let frame = NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame {
        w.setFrameOrigin(
          CGPoint(
            x: max(frame.minX, min(point.x - 149, frame.maxX - 298)),
            y: max(frame.minY, min(point.y - 162, frame.maxY - 324))))
      }
      w.orderFrontRegardless()
    }
  }
  func hide() { panel?.orderOut(nil) }
}
