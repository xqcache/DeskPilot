import IOKit
import ScreenCaptureKit
import SwiftUI

private struct QuickCard<Content: View>: View {
  @Environment(\.colorScheme) private var scheme
  @ViewBuilder let content: () -> Content
  var body: some View {
    VStack(alignment: .leading, spacing: 0) { content() }
      .padding(.horizontal, 14).padding(.vertical, 10)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        scheme == .dark ? Color.primary.opacity(0.045) : Color.white.opacity(0.34),
        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
      )
      .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.075)))
      .shadow(color: .black.opacity(0.035), radius: 3, y: 1)
  }
}

private struct QuietButton: ButtonStyle {
  @State private var hover = false
  func makeBody(configuration: ButtonStyleConfiguration) -> some View {
    configuration.label
      .contentShape(Rectangle())
      .background(
        .primary.opacity(configuration.isPressed ? 0.13 : hover ? 0.06 : 0),
        in: RoundedRectangle(cornerRadius: 8)
      )
      .onHover { hover = $0 }
  }
}

// Drive the actual layout height each frame so AppKit keeps the top edge fixed.
private struct PageHeight: AnimatableModifier {
  var height: CGFloat
  var animatableData: CGFloat {
    get { height }
    set { height = newValue }
  }
  func body(content: Content) -> some View {
    content.frame(height: height > 0 ? height : nil, alignment: .top)
  }
}

enum MetricStrip {
  static let width: CGFloat = 355

  // Both pages move as a single strip. Each page already has 15 pt
  // horizontal padding, leaving a 30 pt gutter between their contents.
  static func offset(direction: CGFloat, progress: CGFloat) -> CGFloat {
    -width * (direction > 0 ? progress : 1 - progress)
  }
}

private struct MetricPages: View {
  @ObservedObject var feed: StatusController
  let group: [Metric]
  let previous: [Metric]
  let pageID: Int
  let interval: Int
  let live: Bool
  let close: () -> Void
  let open: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var started: Int?
  @State private var finished: Int?

  private func page(_ keys: [Metric]) -> some View {
    MetricPopover(feed: feed, group: keys, interval: interval, liveProcesses: live, close: close, open: open)
  }

  var body: some View {
    let direction = DashboardSelection.direction(from: previous, to: group)
    let switching = !reduced && direction != 0 && finished != pageID
    let progress: CGFloat = started == pageID ? 1 : 0
    let pages = switching ? (direction > 0 ? [previous, group] : [group, previous]) : [group]
    HStack(alignment: .top, spacing: 0) {
      ForEach(pages, id: \.self) { keys in
        let current = keys == group
        page(keys).fixedSize()
          .frame(width: MetricStrip.width, height: current ? nil : 0, alignment: .top)
          .allowsHitTesting(current).accessibilityHidden(!current)
      }
    }
    .fixedSize()
    .offset(x: switching ? MetricStrip.offset(direction: direction, progress: progress) : 0)
    .frame(width: MetricStrip.width, alignment: .leading)
    .task(id: pageID) {
      guard switching else { return }
      withAnimation(DashboardSelection.slide, completionCriteria: .removed) {
        started = pageID
      } completion: {
        if started == pageID { finished = pageID }
      }
    }
  }
}

struct Quick: View {
  @ObservedObject var model: Model
  @ObservedObject var pins: Pins
  @ObservedObject var monitors: Monitors
  let dismissQuick: () -> Void
  @State private var displayID: UInt32?
  @State private var showMouse = false
  @AppStorage("dashboard.modules") private var savedModules = ""

  private var layout: QuickLayout { QuickLayout(model.smoke ? "" : savedModules) }
  @ObservedObject private var selection: DashboardSelection
  private var selected: [Metric] {
    get { selection.group }
    nonmutating set { selection.select(newValue) }
  }

  init(model: Model, pins: Pins, monitors: Monitors, dismissQuick: @escaping () -> Void = {},
       selected: [Metric] = [], available: CGSize = CGSize(width: 900, height: 760), selection: DashboardSelection? = nil,
       entranceX: CGFloat = 194) {
    self.entranceX = entranceX
    self.available = available
    self.model = model
    self.pins = pins
    self.monitors = monitors
    self.dismissQuick = dismissQuick
    self.selection = selection ?? DashboardSelection(selected)
    _initialSelection = State(initialValue: !(selection?.group ?? selected).isEmpty)
  }

  private let available: CGSize
  private let entranceX: CGFloat
  @State private var rowPositions: [Metric: CGFloat] = [:]
  @State private var initialSelection: Bool
  @State private var detailHeight: CGFloat = 0
  // Reserve space for the tallest collapsed gauge before the first switch.
  // Keep the menu anchored even when the next page is much taller.
  private var gaugeHeight: CGFloat {
    guard let key = selected.first, DashboardSelection.gauges.contains(key) else { return 0 }
    return min(available.height, 720)
  }
  @Environment(\.accessibilityReduceMotion) private var reduced

  private var detailOrigin: CGPoint {
    CGPoint(x: 355, y: selected.compactMap { rowPositions[$0] }.first ?? 98)
  }

  // Inherit General → Appearance. A quick toggle lasts only for this presentation.
  @Environment(\.colorScheme) private var inheritedScheme
  @State private var temporaryScheme: ColorScheme?
  private var scheme: ColorScheme { temporaryScheme ?? inheritedScheme }
  private var darkMode: Binding<Bool> {
    Binding(get: { scheme == .dark }, set: { temporaryScheme = $0 ? .dark : .light })
  }

  private var app: TargetApp? { model.dashboardTarget }
  private var display: Monitors.Display? {
    monitors.list.first { $0.id == displayID } ?? monitors.list.first
  }
  private var windows: [SCWindow] {
    PinRows.windows(pins.windows, matching: app)
  }
  private var hasWarning: Bool {
    (model.remotePrefs.enabled && !model.smoke
      && (!model.access || !CGPreflightListenEventAccess() || BluetoothAccess.authorized == false))
      || (model.prefs.pin && (!model.screen || !model.access))
      || (model.tree.enabled && model.finderProblem != nil)
      || ((model.prefs.mouse || (model.prefs.display && model.prefs.media))
        && !model.access)
  }

  var body: some View {
    let narrow = available.width < 753
    HStack(alignment: .top, spacing: 10) {
      if !selected.isEmpty {
        MetricPages(feed: model.statusController, group: selected, previous: selection.previous, pageID: selection.pageID,
          interval: model.barPrefs.interval, live: !model.smoke, close: { selected = [] }) {
            model.show(selected.first == .power || selected.first == .cost ? .energy : .status)
          }
          .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
            let animate = !reduced && detailHeight > 0 &&
              DashboardSelection.direction(from: selection.previous, to: selected) != 0
            guard height > 0, height != detailHeight else { return }
            withAnimation(animate ? DashboardSelection.slide : nil) {
              detailHeight = height
            }
          }
          .modifier(PageHeight(height: detailHeight))
          .clipped()
        .modifier(DashboardEntrance(origin: narrow ? CGPoint(x: 355, y: 98) : detailOrigin, closing: selection.closing != nil,
          detail: true, staged: initialSelection && !narrow, limit: available.height))
        .frame(minHeight: gaugeHeight, alignment: .top)
        .zIndex(1)
      }
      if selected.isEmpty || !narrow {
        controls
          .coordinateSpace(name: "dashboardControls")
          .modifier(DashboardEntrance(origin: CGPoint(x: entranceX, y: 0), closing: selection.closing == .main, limit: available.height))
      }
    }
    .onPreferenceChange(MetricRowPositions.self) { rowPositions = $0 }
    .onChange(of: selected) {
      initialSelection = false
      if selected.isEmpty { detailHeight = 0 }
    }
    .font(.system(size: 13)).foregroundStyle(.primary).tint(.blue)
    .environment(\.colorScheme, scheme)
    .onChange(of: inheritedScheme) { temporaryScheme = nil }
    .onChange(of: model.prefs.theme) { temporaryScheme = nil }
    .onChange(of: model.barPrefs.sampled) { _, enabled in
      if !enabled.union(StatusController.gauges).isSuperset(of: selected) { selected = [] }
    }
  }

  private var controls: some View {
    VStack(spacing: 13) {
      header
      if showMouse {
        MouseQuick(model: model, devices: model.wheel.devices, back: { showMouse = false })
      } else {
        QuickMetrics(model: model, feed: model.statusController, selected: Binding(get: { selected }, set: { selected = $0 }))
        Divider()
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
          ForEach([Page.mouse, .pin, .remote]) { page in
            tile(page == .pin ? L("窗口置顶", compact: true) : page.rawValue.uiText, page.symbol, model.enabled(page))
              .contextMenu { Button(L("打开\(page.rawValue.uiText)设置")) { model.show(page) } }
          }
          tile(L("防止休眠"), "cup.and.saucer.fill", $model.keepAwake)
            .disabled(model.suspended != nil)
            .help(L("阻止系统自动休眠，关闭此开关或退出 DeskPilot 时结束"))
          tile(L("滚轮缩放"), "plus.magnifyingglass", $model.prefs.zoom).disabled(!model.prefs.mouse)
          ForEach([Page.finder, .keys]) { page in
            tile(page.rawValue.uiText, page.symbol, model.enabled(page))
              .contextMenu { Button(L("打开\(page.rawValue.uiText)设置")) { model.show(page) } }
          }
          tile(L("深色模式"), "circle.lefthalf.filled", darkMode)
            .help(L("临时切换面板外观，下次打开时使用「通用」中的外观设置"))
        }
        Divider()
        if selection.editingModules {
          QuickModuleEditor(draft: layout, cancel: { selection.editingModules = false }) { next in
            savedModules = next.storage
            selection.editingModules = false
          }
        } else {
          let modules = layout.visible(expanded: selection.extras,
            display: model.prefs.display && display != nil, remote: model.remotePrefs.enabled)
          ForEach(modules, id: \.self) { module in
            if module != modules.first { Divider() }
            moduleView(module)
          }
          if selection.extras { systemControls }
        }
      }
    }
    .font(.system(size: 13)).toggleStyle(PilotSwitch(small: true))
    .padding(15).frame(width: 388).fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private func moduleView(_ module: QuickModule) -> some View {
    switch module {
    case .pin:
      QuickCard {
        targetMenu
        Divider().padding(.vertical, 6)
        pinRow
        if model.prefs.pin && model.screen && !pins.issue.isEmpty {
          Text(pins.issue).font(.caption).foregroundStyle(.orange).fixedSize(
            horizontal: false, vertical: true)
        }
      }
    case .bluetooth:
      QuickBatteries(model: model, monitor: model.statusController.batteries,
                     configure: { model.show(.status) })
    case .display:
      if let display { monitor(display) }
    case .mouse:
      Button { showMouse = true } label: {
        row(.mouse, L("鼠标增强")) {
          Text(model.prefs.zoom ? L("缩放已开启") : L("缩放已关闭")).foregroundStyle(Color.dashboardNote)
          Image(systemName: "chevron.right")
        }.contentShape(Rectangle())
      }.buttonStyle(QuietButton())
    case .remote:
      QuickCard { RemoteQuick(model: model, remote: model.remote) }
    case .more:
      HStack {
        Button { model.show(.status) } label: {
          Label(L("菜单栏设置", compact: true), systemImage: "slider.horizontal.3")
        }
        Spacer()
        Button { selection.editingModules = true } label: {
          Label(L("模块排序", compact: true), systemImage: "arrow.up.arrow.down")
        }.help(L("拖动调整模块顺序和常驻位置"))
        Spacer()
        if hasWarning { Circle().fill(.orange).frame(width: 6, height: 6) }
        Button { selection.extras.toggle() } label: {
          Label(L("更多控制"), systemImage: selection.extras ? "chevron.up" : "chevron.down")
        }
      }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Color.dashboardNote)
    }
  }

  private var systemControls: some View {
    VStack(spacing: 10) {
      HStack {
        Toggle(L("显示器控制"), isOn: model.enabled(.display)).font(.system(size: 12))
          .contextMenu { Button(L("打开显示器设置")) { model.show(.display) } }
        Spacer()
        Button {
          model.toggleAll()
        } label: {
          Label(
            model.suspended == nil ? L("暂停全部") : L("恢复全部"),
            systemImage: model.suspended == nil ? "pause.fill" : "play.fill"
          )
          .font(.system(size: 11, weight: .medium)).foregroundStyle(.primary)
          .padding(.horizontal, 5).padding(.vertical, 3)
        }.buttonStyle(QuietButton())
      }.padding(.leading, 5)
      HStack {
        Button {
          model.show(.privacy)
        } label: {
          HStack(spacing: 5) {
            PageIcon(page: .privacy, size: 22)
            Text(L("权限管理"))
            if hasWarning { Circle().fill(.orange).frame(width: 6, height: 6) }
          }.padding(.vertical, 5).padding(.horizontal, 6)
        }
        Spacer()
        Button {
          NSApp.terminate(nil)
        } label: {
          Text(L("退出 DeskPilot")).padding(.vertical, 5).padding(.horizontal, 6)
        }.help(L("退出 DeskPilot"))
      }.buttonStyle(QuietButton()).font(.system(size: 12, weight: .medium)).foregroundStyle(
        Color.dashboardNote)
    }
  }

  private var header: some View {
    HStack(spacing: 9) {
      Button { model.show(.home) } label: {
        HStack {
          AppMark(size: 25)
          Text("DeskPilot").font(.system(size: 16, weight: .bold, design: .rounded))
        }
      }.help(L("打开设置"))
      Spacer()
      Text(Self.machine).font(.system(size: 12)).foregroundStyle(Color.dashboardNote)
      Button { model.show(.status) } label: {
        Image(systemName: "slider.horizontal.3").frame(width: 26, height: 26)
      }.help(L("菜单栏设置"))
    }.buttonStyle(QuietButton())
  }

  private static let machine: String = {
    let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
    guard entry != 0 else { return "Mac" }
    defer { IOObjectRelease(entry) }
    guard let data = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data,
      let name = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters),
      !name.isEmpty else { return "Mac" }
    return name.components(separatedBy: " (").first ?? name
  }()

  private var targetMenu: some View {
    HStack(spacing: 9) {
      if let app, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id) {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().interpolation(.high)
          .frame(width: 30, height: 30)
      } else {
        Badge(symbol: "app.dashed", color: .gray, size: 29)
      }
      Menu {
        Button {
          model.selected = nil
        } label: {
          if model.selected == nil {
            Label(L("跟随当前活动应用"), systemImage: "checkmark")
          } else {
            Text(L("跟随当前活动应用"))
          }
        }
        if let front = model.dashboardFront ?? model.front { Button(L("固定选择 · ") + front.name) { model.selected = front } }
        Divider()
        Menu(L("运行中的应用程序")) {
          ForEach(model.appsIncludingSelf(), id: \.pid) { a in
            Button {
              model.selected = a
            } label: {
              Label {
                Text(a.name + "     " + String(a.pid ?? 0))
              } icon: {
                AppGlyph(id: a.id, size: 18)
              }
            }
          }
        }
        Button(L("从访达中选择…")) { model.choose { model.selected = $0 } }
      } label: {
        HStack(spacing: 6) {
          Text(app?.name ?? L("选择应用")).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            .truncationMode(.middle).frame(maxWidth: 155, alignment: .leading)
          Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Color.dashboardNote)
        }
      }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .frame(maxWidth: 179, alignment: .leading).clipped().help(app?.name ?? L("选择应用"))
      Spacer(minLength: 0)
      if model.selected == nil {
        Text(L("跟随前台")).font(.system(size: 12)).foregroundStyle(Color.dashboardNote)
      } else {
        Button(L("跟随前台")) { model.selected = nil }.font(.callout).buttonStyle(InlineAction())
      }
    }.padding(.vertical, 2)
  }
  private func row<T: View>(_ page: Page, _ name: String, @ViewBuilder control: () -> T)
    -> some View
  {
    HStack(spacing: 11) {
      PageIcon(page: page, size: 24)
      Text(name)
      Spacer(minLength: 5)
      control()
    }.frame(height: 43)
  }
  private func menuText(_ value: String) -> some View {
    HStack(spacing: 5) {
      Text(value).lineLimit(1)
      Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
    }.font(.system(size: 13, weight: .medium)).foregroundStyle(.primary)
  }
  private var pinRow: some View {
    row(.pin, L("窗口置顶", compact: true)) {
      if !model.prefs.pin {
        Button(L("前往设置")) { model.show(.pin) }.buttonStyle(InlineAction()).font(.callout)
      } else if !model.screen {
        Button {
          model.show(.privacy)
        } label: {
          Label(pins.captureDenied ? L("检查录屏权限") : L("允许录屏"), systemImage: "lock").font(
            .system(size: 12, weight: .medium)
          )
          .foregroundStyle(.orange)
        }.buttonStyle(.plain)
      } else {
        Button {
          dismissQuick()
          DispatchQueue.main.async { model.pickWindow() }
        } label: {
          Label(L("点选窗口"), systemImage: "scope")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.primary).padding(.horizontal, 8).padding(.vertical, 5)
            .background(Color.accentColor.opacity(0.1), in: Capsule())
        }.buttonStyle(.plain).fixedSize().help(L("点击屏幕上的窗口以置顶或取消置顶，按 Esc 取消选择"))
        Menu {
          if windows.isEmpty { Text(L("当前应用没有可置顶的窗口")) }
          ForEach(windows, id: \.windowID) { w in
            let title =
              w.title?.trimmed.isEmpty == false
              ? w.title! : (app?.name ?? L("窗口")) + " · \(w.windowID)"
            Button {
              pins.toggle(w, model.prefs)
            } label: {
              if pins.pinned[w.windowID] != nil {
                Label(title, systemImage: "checkmark")
              } else {
                Text(title)
              }
            }
          }
          Divider()
          Button(L("刷新窗口")) { pins.refresh() }
          if !pins.pinned.isEmpty {
            Button(L("取消全部置顶")) {
              pins.stop(reveal: true)
              pins.refresh()
            }
          }
        } label: {
          menuText(L("窗口列表"))
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
      }
    }
  }
  private func monitor(_ d: Monitors.Display) -> some View {
    VStack(spacing: 7) {
      HStack(spacing: 4) {
        level(d, false)
        Menu {
          if monitors.list.count > 1 {
            ForEach(monitors.list) { item in Button(item.name) { displayID = item.id } }
            Divider()
          }
          if d.maxBright > 0 {
            Button(d.software ? L("使用 DDC/CI") : L("使用软件调光")) { monitors.useSoftware(d.id, !d.software) }
          }
          Button(L("检测 DDC/CI")) { monitors.scan(hardware: true) }.disabled(monitors.probing)
          Button(L("恢复软件亮度")) {
            for item in monitors.list where item.software { monitors.set(item.id, 100) }
          }.disabled(monitors.probing)
          Divider()
          Button(L("显示器设置…")) { model.show(.display) }
        } label: {
          Image(systemName: "ellipsis").font(.system(size: 16)).foregroundStyle(Color.dashboardNote)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(
          L("切换显示器和调光方式"))
      }.frame(height: 26)
      if d.maxVolume > 0 && model.prefs.panelVolume { level(d, true) }
      if !monitors.message.isEmpty {
        Text(monitors.message).font(.caption).foregroundStyle(Color.dashboardNote)
      }
    }
  }
  private func level(_ d: Monitors.Display, _ sound: Bool) -> some View {
    let value = sound ? d.volume : d.software ? d.dim : d.brightness
    return HStack(spacing: 9) {
      if sound {
        Button {
          _ = monitors.adjust(7, display: d.id)
        } label: {
          Image(systemName: value == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(
            width: 20)
        }.buttonStyle(.plain).help(L("切换静音"))
      } else {
        Image(systemName: "sun.max").frame(width: 20)
      }
      Text(d.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
        .frame(width: 80, alignment: .leading)
      DashboardSlider(value: Binding(get: { value }, set: { monitors.set(d.id, $0, volume: sound) }),
                      minimum: d.software && !sound ? 15 : 0)
      .accessibilityLabel(sound ? L("音量") : L("亮度"))
      Text("\(Int(value.rounded()))%").monospacedDigit().foregroundStyle(Color.dashboardNote).frame(
        width: 42, alignment: .trailing)
    }.frame(height: 26).disabled(monitors.probing)
  }
  private func tile(_ name: String, _ symbol: String, _ state: Binding<Bool>) -> some View {
    let on = state.wrappedValue
    return Button { state.wrappedValue.toggle() } label: {
      VStack(spacing: 5) {
        Image(systemName: symbol).font(.system(size: 17, weight: .medium)).frame(height: 21)
          .foregroundStyle(on ? (scheme == .dark ? Color(red: 0.50, green: 0.78, blue: 1) : Color.blue) : Color.primary)
        Text(name).font(.system(size: 12, weight: on ? .semibold : .medium)).lineLimit(1)
          .foregroundStyle(.primary)
      }.frame(maxWidth: .infinity).frame(height: 60)
        .background(on ? Color(red: 0.36, green: 0.62, blue: 1).opacity(0.18) : Color.primary.opacity(0.055),
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(
          on ? Color(red: 0.50, green: 0.76, blue: 1).opacity(0.43) : Color.primary.opacity(0.14)))
        .overlay(alignment: .topTrailing) {
          if on { Circle().fill(Color(red: 0.50, green: 0.78, blue: 1)).frame(width: 5, height: 5).padding(7) }
        }
    }.buttonStyle(QuietButton()).accessibilityValue(on ? L("已开启") : L("已关闭"))
      .help(on ? L("关闭\(name)") : L("开启\(name)"))
  }
}

// The track and the pointer share the same bounds, including inside the Metal layer.
struct DashboardSlider: View {
  @Binding var value: Double
  let minimum: Double
  @Environment(\.colorScheme) private var scheme
  @GestureState private var editing = false
  private static let radius: CGFloat = 7

  static func level(at x: CGFloat, width: CGFloat, minimum: Double) -> Double {
    let travel = max(1, width - 2 * radius)
    let fraction = min(1, max(0, (x - radius) / travel))
    return (minimum + Double(fraction) * (100 - minimum)).rounded()
  }

  var body: some View {
    GeometryReader { geo in
      let fraction = min(1, max(0, (value - minimum) / (100 - minimum)))
      let offset = max(0, geo.size.width - 2 * Self.radius) * CGFloat(fraction)
      ZStack(alignment: .leading) {
        Capsule().fill(.primary.opacity(0.16)).frame(height: 6)
        Capsule().fill(scheme == .dark ? Color.white : Color.blue)
          .frame(width: offset + Self.radius, height: 6)
        Circle().fill(.white).frame(width: 2 * Self.radius, height: 2 * Self.radius)
          .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
          .scaleEffect(editing ? 1.1 : 1).offset(x: offset)
      }
      .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
      .contentShape(Rectangle())
      .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
        .updating($editing) { _, active, _ in active = true }
        .onChanged { event in
          let next = Self.level(at: event.location.x, width: geo.size.width, minimum: minimum)
          if value != next { value = next }
        })
    }
    .frame(minWidth: 40).frame(height: 26)
    .focusable()
    .onMoveCommand { direction in
      switch direction {
      case .left, .down: value = max(minimum, value - 1)
      case .right, .up: value = min(100, value + 1)
      default: break
      }
    }
    .accessibilityRepresentation { Slider(value: $value, in: minimum...100, step: 1) }
  }
}
