import AppKit
import SwiftUI

/// The permission panel needs a file URL for the running .app, including builds outside /Applications.
struct PermissionApp {
  let url: URL
  init?(_ url: URL = Bundle.main.bundleURL) {
    guard url.isFileURL, url.pathExtension.lowercased() == "app" else { return nil }
    self.url = url.standardizedFileURL
  }
  var writer: NSURL { url as NSURL }
  var shortPath: String { (url.path as NSString).abbreviatingWithTildeInPath }
  func reveal() { NSWorkspace.shared.activateFileViewerSelecting([url]) }
}

final class FileDragView: NSView, NSDraggingSource {
  var app: PermissionApp?
  var finishDrag: () -> Void = {}
  override var needsPanelToBecomeKey: Bool { false }
  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
  override func mouseDown(with event: NSEvent) {}
  override func mouseDragged(with event: NSEvent) {
    guard let app else { return }
    let item = NSDraggingItem(pasteboardWriter: app.writer)
    let point = convert(event.locationInWindow, from: nil)
    let icon = NSWorkspace.shared.icon(forFile: app.url.path)
    item.setDraggingFrame(
      NSRect(x: point.x - 28, y: point.y - 28, width: 56, height: 56), contents: icon)
    beginDraggingSession(with: [item], event: event, source: self)
  }
  func draggingSession(
    _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation {
    [.copy, .generic, .link]
  }
  func draggingSession(
    _ session: NSDraggingSession, endedAt screenPoint: NSPoint,
    operation: NSDragOperation
  ) {
    finishDrag()
  }
  func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }
}

private struct DragSurface: NSViewRepresentable {
  let app: PermissionApp
  let finishDrag: () -> Void
  func makeNSView(context: Context) -> FileDragView { FileDragView() }
  func updateNSView(_ view: FileDragView, context: Context) {
    view.app = app
    view.finishDrag = finishDrag
  }
}

private struct DragTile: View {
  let app: PermissionApp
  let finishDrag: () -> Void
  var floating = false
  @State private var hover = false
  var body: some View {
    let layout =
      floating ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 6))
    layout {
      Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().interpolation(
        .high
      ).frame(width: 64, height: 64)
      VStack(alignment: .leading, spacing: 7) {
        if floating { Text(app.url.lastPathComponent).font(.sectionTitle) }
        Label(L("按住拖动"), systemImage: "hand.draw").font(.system(size: 13, weight: .medium))
          .foregroundStyle(Color.textInk)
      }
    }
    .frame(width: floating ? 252 : 192, height: floating ? 100 : 120)
    .background(.blue.opacity(hover ? 0.14 : 0.065), in: RoundedRectangle(cornerRadius: 13))
    .overlay {
      RoundedRectangle(cornerRadius: 13).stroke(
        .blue.opacity(hover ? 0.95 : 0.55),
        style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
    }
    .overlay { DragSurface(app: app, finishDrag: finishDrag) }
    .onHover { hover = $0 }
    .help(L("按住图标或名称，将应用拖到系统设置的权限列表或文件选取窗口"))
    .accessibilityElement(children: .combine)
    .accessibilityLabel(L("拖动 DeskPilot 应用"))
    .accessibilityAction(named: L("在访达中显示")) { app.reveal() }
  }
}

struct PermissionCard: View {
  let app: PermissionApp
  var dismissPanel: () -> Void = {}
  let float: () -> Void
  @State private var copied = false

  var body: some View {
    Box(inset: 18) {
      HStack(spacing: 23) {
        DragTile(app: app, finishDrag: dismissPanel).help(app.shortPath)
        VStack(alignment: .leading, spacing: 8) {
          Text(L("先在系统设置中解锁，再拖入应用")).font(.sectionTitle)
          Text(L("将左侧图标拖到权限列表，或拖入「＋」打开的选取窗口。")).foregroundStyle(Color.quiet)
          Text(L("浮窗只在手动打开时显示，拖放结束后自动收起。")).foregroundStyle(Color.quiet)
          HStack(spacing: 10) {
            Button(L("悬浮显示"), systemImage: "macwindow.on.rectangle", action: float)
            Button(L("在访达中显示")) {
              dismissPanel()
              app.reveal()
            }.help(app.shortPath)
            Button(copied ? L("已复制") : L("复制路径")) {
              let board = NSPasteboard.general
              board.clearContents()
              copied = board.setString(app.url.path, forType: .string)
            }.help(app.shortPath + L(" · 在选取窗口按 ⇧⌘G 粘贴路径"))
          }.buttonStyle(Pill(small: true)).padding(.top, 6)
        }.font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
      }.padding(.vertical, 17)
    }
    .task(id: copied) {
      guard copied else { return }
      try? await Task.sleep(for: .seconds(2))
      copied = false
    }
  }
}

private struct FloatingTile: View {
  let dismissPanel: () -> Void
  let app: PermissionApp
  var body: some View {
    VStack(spacing: 16) {
      DragTile(app: app, finishDrag: dismissPanel, floating: true)
      Text(L("拖到权限列表，松手后浮窗自动收起")).font(.callout).foregroundStyle(.secondary)
      Button(L("在访达中显示")) {
        dismissPanel()
        app.reveal()
      }.buttonStyle(InlineAction())
    }.padding(15)
  }
}

// A nonactivating NSPanel can still become key. Dragging needs pointer events only.
private final class PointerOnlyPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

final class PermissionPanel {
  private var panel: NSPanel?

  func show() {
    guard let app = PermissionApp() else { return }
    let frame = (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame
    let window = panel ?? makePanel(app)
    panel = window
    window.title = L("拖动 DeskPilot")
    if !window.isVisible, let frame {
      window.setFrameTopLeftPoint(
        NSPoint(x: frame.maxX - window.frame.width - 20, y: frame.maxY - 32))
    }
    window.orderFront(nil)
  }
  func makePanel(_ app: PermissionApp) -> NSPanel {
    let window = PointerOnlyPanel(
      contentRect: .zero,
      styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
    let view = NSHostingView(
      rootView: FloatingTile(
        dismissPanel: { [weak window] in
          window?.orderOut(nil)
        }, app: app))
    window.setContentSize(view.fittingSize)
    window.contentView = view
    window.becomesKeyOnlyIfNeeded = true
    window.animationBehavior = .none
    window.isReleasedWhenClosed = false
    window.hidesOnDeactivate = false
    window.level = .floating
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    return window
  }
  func hide() { panel?.orderOut(nil) }
}
