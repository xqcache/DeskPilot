import ScreenCaptureKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

enum Page: String, CaseIterable, Identifiable {
  case home = "概览"
  case keys = "快捷键"
  case finder = "访达增强"
  case mouse = "鼠标增强"
  case display = "显示器"
  case pin = "窗口置顶"
  case remote = "遥控器"
  case status = "菜单栏增强"
  case energy = "用电统计"
  case general = "通用"
  case privacy = "权限管理"
  case about = "关于"
  var id: Self { self }
  static let modules: [Self] = [.keys, .finder, .mouse, .display, .pin, .remote]
  static let features: [Self] = [.keys, .finder, .mouse, .status, .display, .pin, .remote]
  var color: Color {
    switch self {
    case .energy: return .green
    case .remote: return .indigo
    case .pin: return .pink
    case .mouse: return .purple
    case .display: return .orange
    case .privacy: return .green
    case .general: return .gray
    default: return .blue
    }
  }
  var symbol: String {
    switch self {
    case .home: return "square.grid.2x2"
    case .keys: return "command"
    case .finder: return "folder"
    case .mouse: return "computermouse"
    case .display: return "display"
    case .pin: return "pin.fill"
    case .remote: return "av.remote.fill"
    case .privacy: return "lock.shield"
    case .status: return "menubar.rectangle"
    case .energy: return "bolt.fill"
    case .general: return "gearshape"
    case .about: return "info.circle"
    }
  }
}
enum QuickSource { case settings, menuBar, shortcut }

struct TargetApp: Identifiable, Hashable {
  var id: String
  var name: String
  var pid: pid_t?
  init?(_ app: NSRunningApplication) {
    guard let bid = app.bundleIdentifier, app.activationPolicy == .regular,
      app.processIdentifier != getpid()
    else { return nil }
    id = bid
    name = app.localizedName ?? bid
    pid = app.processIdentifier
  }
  init(_ bid: String) {
    id = bid
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
      name = FileManager.default.displayName(atPath: url.path)
    } else {
      name = bid
    }
  }
}
final class Model: ObservableObject {
  @Published var language = AppLanguage.selection {
    didSet {
      guard oldValue != language, !smoke else { return }
      UserDefaults.standard.set(language.rawValue, forKey: AppLanguage.preference)
      AppLanguage.refresh()
      languageChanged?()
    }
  }
  var languageChanged: (() -> Void)?
  @Published var page = Page.home {
    didSet { if page != oldValue { updateMouseInspector() } }
  }
  // NSHostingController retains the settings view across close and hide.
  // Its onDisappear alone cannot reliably release live device callbacks.
  private var settingsVisible = false
  func setSettingsVisible(_ visible: Bool) {
    guard settingsVisible != visible else { return }
    settingsVisible = visible
    updateMouseInspector()
  }
  private func updateMouseInspector() {
    if !smoke { wheel.devices.inspect(settingsVisible && page == .mouse) }
  }
  @Published var selected: TargetApp?
  @Published var apps = [TargetApp]()
  @Published var front: TargetApp?
  @Published var access = false
  @Published var screenPreflight = false
  var screen: Bool { screenPreflight && !pins.captureDenied }
  @Published var extensionOn = false
  @Published var finderRegistration = FinderRegistration.unknown
  @Published var finderBusy = false
  var finderRefreshPending = false
  @Published var finderNotice = ""
  @Published var finderReceipt: FinderReceipt?
  @Published var message = ""
  let storage: SettingsStorage
  @Published private(set) var isPaused = false
  private var finderPause: FinderPause?
  private var resumeAwake = false
  func toggleAll() {
    if isPaused {
      isPaused = false
      finderPause = nil
      if resumeAwake { keepAwake = true }
      resumeAwake = false
      if smoke { keys.paused = !prefs.keys; return }
      pins.paused = false
      monitors.setPaused(false)
      wheel.devices.setPaused(false)
      apply(nil)
      statusController.setPaused(false)
      refresh()
    } else {
      if !smoke {
        do { finderPause = try FinderPause(directory: storage.directory) }
        catch { message = L("无法暂停访达增强，模块状态未更改。"); return }
      }
      isPaused = true
      resumeAwake = keepAwake
      if keepAwake { keepAwake = false }
      keys.paused = true
      guard !smoke else { return }
      wheel.apply(MouseRuntime())
      wheel.devices.setPaused(true)
      pins.paused = true
      pins.stop(reveal: true)
      monitors.setPaused(true)
      remote.configure(RemotePreferences())
      statusController.setPaused(true)
    }
  }
  @Published var prefs = Preferences() {
    didSet {
      if !smoke {
        do { try storage.save(prefs) }
        catch { message = L("保存失败。") + error.localizedDescription }
      }
      apply(oldValue)
    }
  }
  @Published private(set) var tree = MenuTree()
  let statusController = StatusController()
  // A user-initiated, session-only idle sleep assertion. Explicit Sleep still works.
  private var idleToken: NSObjectProtocol?
  @Published var keepAwake = false {
    didSet {
      guard keepAwake != oldValue, !smoke else { return }
      if keepAwake {
        idleToken = ProcessInfo.processInfo.beginActivity(
          options: .idleSystemSleepDisabled, reason: L("DeskPilot · 防止休眠"))
      } else if let token = idleToken {
        ProcessInfo.processInfo.endActivity(token)
        idleToken = nil
      }
    }
  }
  var barPrefs: BarPreferences {
    get { prefs.bar ?? BarPreferences() }
    set { prefs.bar = newValue }
  }
  let remote: RemoteControl
  var remotePrefs: RemotePreferences {
    get { prefs.remote ?? RemotePreferences() }
    set { prefs.remote = newValue }
  }
  let keys: Store
  var recordingInput: Bool {
    get { keys.recording }
    set { keys.recording = newValue }
  }
  let permissionPanel = PermissionPanel()
  let wheel = Wheel(), pins = Pins(), monitors = Monitors()
  let smoke: Bool
  @Published var mouseTab = 0
  var show: (Page) -> Void = { _ in }
  var openQuick: (QuickSource) -> Void = { _ in }
  var openMetric: (NSStatusBarButton, [Metric]) -> Void = { _, _ in }
  var pickWindow: () -> Void = {}
  var target: TargetApp? { selected ?? front }
  // Keep the last external app for actions that operate on other processes.
  // The dashboard can also target our settings window, but never its own floating panel.
  @Published private(set) var dashboardFront: TargetApp?
  var dashboardTarget: TargetApp? { selected ?? dashboardFront ?? front }

  func appsIncludingSelf(currentID: String? = Bundle.main.bundleIdentifier) -> [TargetApp] {
    guard let currentID, !currentID.isEmpty, !apps.contains(where: { $0.id == currentID })
    else { return apps }
    var current = TargetApp(currentID)
    current.pid = getpid()
    var result = apps
    let index = result.firstIndex { current.name.localizedStandardCompare($0.name) == .orderedAscending }
    result.insert(current, at: index ?? result.endIndex)
    return result
  }

  func captureDashboardFront(
    settingsNumber: CGWindowID?, settingsActive: Bool, source: QuickSource = .menuBar,
    windows: () -> [AppResolver.WindowCandidate] = AppResolver.windowsOnScreen,
    currentID: String? = Bundle.main.bundleIdentifier
  ) {
    func settingsOnTop(_ number: CGWindowID) -> Bool {
      // A status item may take focus. Compare ordinary application windows,
      // skipping menu extras and our own auxiliary windows even at layer zero.
      let regularPIDs = Set(apps.compactMap(\.pid))
      for window in windows() where window.layer == 0 && window.bounds.width > 1
        && window.bounds.height > 1
      {
        if window.pid == getpid() {
          if window.number == number { return true }
        } else if regularPIDs.contains(window.pid) {
          return false
        }
      }
      return false
    }
    let followsSettings = source == .settings || settingsNumber.map {
      $0 != 0 && (settingsActive || settingsOnTop($0))
    } == true
    guard followsSettings else {
      dashboardFront = front
      return
    }
    dashboardFront = appsIncludingSelf(currentID: currentID).first { $0.pid == getpid() } ?? front
  }

  init(smoke: Bool, previewDirectory: URL? = nil) {
    self.smoke = smoke
    remote = RemoteControl(preview: smoke)
    storage = SettingsStorage()
    if smoke {
      let url = (previewDirectory ?? URL(fileURLWithPath: CommandLine.arguments.last!)).appending(path: "rules.json")
      keys = Store(file: url, keys: InactiveKeys())
    } else {
      let persisted = storage.loadPreferences()
      keys = Store(file: storage.rules, paused: !persisted.keys)
      prefs = persisted
      tree = storage.loadMenu()
      keys.runner.internalAction = { [weak self] in self?.run($0) }
      wheel.media = { [weak self] key, down in self?.monitors.adjust(key, execute: down) ?? false }
      wheel.runRule = { [weak self] r in self?.keys.runner.perform(r) }
      remote.runRule = { [weak self] r in self?.keys.runner.perform(r) }
      remote.recording = { [weak self] in self?.recordingInput ?? true }
      wheel.pause = { [weak self] in self?.prefs.mouse = false }
      wheel.recording = { [weak self] in self?.recordingInput ?? false }
      wheel.learned = { [weak self] id, key in
        guard let self, self.mouseConfig.learned[id]?.contains(key) != true else { return }
        self.mouseConfig.learned[id, default: []].insert(key)
      }
      refresh()
      apply(nil)
    }
  }
  @discardableResult func run(_ action: Builtin) -> String? {
    guard !isPaused || action == .quick else { return L("已暂停") }
    switch action {
    case .quick: openQuick(.shortcut)
    case .smooth:
      guard prefs.mouse else { return L("请先启用鼠标增强。") }
      let v = mouseValue(MouseScope(), \.smooth)
      v.wrappedValue.toggle()
    case .pin:
      guard prefs.pin, screen else { return L("请先开启窗口置顶和录屏权限。") }
      let current = NSWorkspace.shared.frontmostApplication
      guard
        let pid = (current?.processIdentifier == getpid() ? front?.pid : current?.processIdentifier)
      else { return L("没有可用的前台应用。") }
      pins.top(pid, prefs)
    case .unpin:
      pins.stop(reveal: true)
      if prefs.pin { pins.refresh() }
    case .up, .down, .mute:
      guard prefs.display, monitors.adjust(action == .up ? 2 : action == .down ? 3 : 7) else {
        return L("没有支持此动作的显示器。")
      }
    }
    return nil
  }
  func refresh() {
    guard !smoke else { return }
    access = AXIsProcessTrusted()
    if remotePrefs.enabled && !isPaused { remote.refresh() }
    if access { PinPlacement.recover(excluding: Set(pins.pinned.keys)) }
    screenPreflight = CGPreflightScreenCaptureAccess()
    refreshFinder()
    keys.refreshLogin()
    refreshApplications()
    guard !isPaused else { return }
    if prefs.pin && screenPreflight { pins.refresh() } else if !screenPreflight { pins.stop() }
    if !access || !wheel.active { wheel.apply(prefs.mouseRuntime) }
  }
  func refreshApplications() {
    if let app = NSWorkspace.shared.frontmostApplication, let a = TargetApp(app) { front = a }
    if let pid = selected?.pid,
      NSRunningApplication(processIdentifier: pid)?.bundleIdentifier != selected?.id,
      let id = selected?.id
    {
      selected = TargetApp(id)
    }
    apps = NSWorkspace.shared.runningApplications.compactMap(TargetApp.init).sorted {
      $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
  }
  func apply(_ old: Preferences?) {
    if old?.theme != prefs.theme {
      NSApp.appearance =
        prefs.theme == "深色"
        ? NSAppearance(named: .darkAqua) : prefs.theme == "浅色" ? NSAppearance(named: .aqua) : nil
    }
    if smoke || isPaused { return }
    if old == nil || old?.bar != prefs.bar {
      statusController.configure(barPrefs, model: self)
      if var previous = old {
        previous.bar = prefs.bar
        if previous == prefs { return }
      }
    }
    if old?.remote != prefs.remote {
      remote.configure(remotePrefs)
      if var previous = old {
        previous.remote = prefs.remote
        if previous == prefs { return }
      }
    }
    keys.paused = !prefs.keys
    wheel.apply(prefs.mouseRuntime)
    if prefs.pin {
      pins.update(prefs)
      if old?.pin == false { pins.refresh() }
    } else {
      pins.stop(reveal: old?.pin == true)
    }
    if old?.display != prefs.display {
      if prefs.display { monitors.scan(hardware: false) } else { monitors.reset() }
    }
  }
  func reloadTree(_ value: MenuTree) { tree = value }
  func commit(_ change: (inout MenuTree) -> Void) {
    var next = tree
    change(&next)
    do {
      if !smoke { try storage.save(next) }
      tree = next
      message = ""
    } catch { message = L("保存失败。") + error.localizedDescription }
  }
  func enabled(_ p: Page) -> Binding<Bool> {
    Binding(
      get: {
        switch p {
        case .remote: return self.remotePrefs.enabled
        case .keys: return self.prefs.keys
        case .finder: return self.tree.enabled
        case .mouse: return self.prefs.mouse
        case .display: return self.prefs.display
        case .pin: return self.prefs.pin
        default: return false
        }
      },
      set: { v in
        switch p {
        case .remote: self.remotePrefs.enabled = v
        case .keys: self.prefs.keys = v
        case .finder: self.commit { $0.enabled = v }
        case .mouse: self.prefs.mouse = v
        case .display: self.prefs.display = v
        case .pin: self.prefs.pin = v
        default: break
        }
      })
  }
  func choose(_ complete: @escaping (TargetApp) -> Void) {
    NSApp.activate(ignoringOtherApps: true)
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.applicationBundle]
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier {
      complete(TargetApp(id))
    }
  }
  func settings(_ pane: String) {
    // Open one destination. A second permission prompt or a floating helper can
    // compete with the authentication sheet that System Settings presents.
    permissionPanel.hide()
    if pane == "Finder" {
      refreshFinder(register: !extensionOn, openSettings: true)
      return
    }
    if let url = URL(
      string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane)
    {
      NSWorkspace.shared.open(url)
    }
  }
}
private final class InactiveKeys: KeyRegistry {
  var pressed: ((Combo) -> Void)?
  func acquire(_ combo: Combo) -> String? { nil }
  func retainOnly(_ keys: Set<Combo>) {}
  func releaseHeld() {}
}
@main final class Pilot: NSObject, NSApplicationDelegate, NSWindowDelegate {
  static let delegate = Pilot()
  static func main() {
    let app = NSApplication.shared
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
  }
  var model: Model!
  let dashboard = QuickWindow()
  var status: NSStatusItem?
  var window: NSWindow?
  func applicationDidFinishLaunching(_ notification: Notification) {
    if CommandLine.arguments.dropFirst().first == FinderReveal.command {
      Task { @MainActor in
        if let file = FinderReveal.requestedFile() { await FinderRename.begin(file) }
        exit(0)
      }
      return
    }
    if CommandLine.arguments.dropFirst().first == "--check-rename" {
      Task { @MainActor in
        do {
          try await FinderRename.check()
          exit(0)
        } catch {
          print(error.localizedDescription)
          exit(1)
        }
      }
      return
    }
    if CommandLine.arguments.dropFirst().first == "--pin-fixture" {
      PinCheck.fixture()
      return
    }
    if CommandLine.arguments.dropFirst().first == "--check-mouse" {
      let input = MouseDevices()
      print("accessibility", AXIsProcessTrusted(), "monitor", CGPreflightListenEventAccess())
      input.inspect(true)
      DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
        print("status", input.status)
        for d in input.connected {
          print(d.id, d.name, d.transport, d.buttons.sorted(), input.hardware[d.id] as Any)
        }
        input.stop()
        exit(0)
      }
      return
    }
    if CommandLine.arguments.dropFirst().first == "--check-batteries" {
      let monitor = BatteryMonitor()
      monitor.browse(true)
      DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
        print("Bluetooth", monitor.message, "devices", monitor.reports.count)
        for item in monitor.reports {
          print(item.device.name, item.label, item.detail)
        }
        monitor.browse(false)
        exit(0)
      }
      return
    }
    if CommandLine.arguments.dropFirst().first == "--check-pin" {
      Task { @MainActor in exit(await PinCheck.run()) }
      return
    }
    let smoke = CommandLine.arguments.contains("--render") && CommandLine.arguments.count == 3
    screenLayout = PinGeometry.displays
    model = Model(smoke: smoke)
    model.show = { [weak self] in self?.show($0) }
    if smoke {
      model.monitors.scan(hardware: false)
      render()
      return
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(localeChanged), name: NSLocale.currentLocaleDidChangeNotification,
      object: nil)
    model.languageChanged = { [weak self] in
      self?.dashboard.dismiss()
      self?.model.statusController.close()
      self?.installMenus()
    }
    model.openQuick = { [weak self] in self?.toggle(from: $0) }
    model.pickWindow = { [weak self] in self?.beginSelection() }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    status = item
    item.button?.image = DeskMark.menu
    item.button?.target = self
    item.button?.action = #selector(statusClick(_:))
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    model.openMetric = { [weak self] button, group in
      guard let self else { return }
      self.model.refreshApplications()
      self.openDashboard(button, group: group)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(screens), name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    if CommandLine.arguments.contains("--mouse") {
      show(.mouse)
    } else if CommandLine.arguments.contains("--permissions") {
      show(.privacy)
    } else if !UserDefaults.standard.bool(forKey: "welcomed") {
      UserDefaults.standard.set(true, forKey: "welcomed")
      show(.home)
    }
  }
  private var screenLayout = [CGRect]()
  @objc func screens() {
    dashboard.close()
    guard let model else { return }
    let changed = screenLayout != PinGeometry.displays
    screenLayout = PinGeometry.displays
    model.pins.picker.cancel()
    if changed && !model.pins.pinned.isEmpty {
      model.pins.stop()
      if model.prefs.pin { model.pins.refresh() }
    }
    if model.prefs.display { model.monitors.scan(hardware: false) }
  }
  private func beginSelection() {
    guard !model.isPaused, model.prefs.pin, !model.pins.picker.active else { return }
    guard model.screen, CGPreflightScreenCaptureAccess() else {
      show(.privacy)
      return
    }
    guard window?.attachedSheet == nil else {
      window?.makeKeyAndOrderFront(nil)
      return
    }
    dashboard.close()
    model.permissionPanel.hide()
    let restore = window?.isVisible == true
    if restore { window?.orderOut(nil) }
    let pins = model.pins
    pins.issue = ""
    pins.picker.begin(
      mirrors: { [weak pins] in pins?.mirrorWindows() ?? [:] },
      pinned: { [weak pins] in pins.map { Set($0.pinned.keys) } ?? [] }
    ) { [weak self] selection in
      guard let self else { return }
      if restore { self.window?.orderFront(nil) }
      if let selection { self.model.pins.select(selection, self.model.prefs) }
    }
  }
  func applicationDidBecomeActive(_ notification: Notification) { model?.refresh() }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    guard let model else { return false }
    show(model.page)
    return true
  }
  static func isContextClick(_ type: NSEvent.EventType, flags: NSEvent.ModifierFlags) -> Bool {
    type == .rightMouseUp || (type == .leftMouseUp && flags.contains(.control))
  }

  @objc private func statusClick(_ button: NSStatusBarButton) {
    guard let event = NSApp.currentEvent,
      Self.isContextClick(event.type, flags: event.modifierFlags)
    else {
      toggle(from: .menuBar)
      return
    }
    dashboard.close()
    let anchor = NSPoint(
      x: button.bounds.minX, y: button.isFlipped ? button.bounds.maxY : button.bounds.minY)
    button.highlight(true)
    defer { button.highlight(false) }
    statusMenu().popUp(positioning: nil, at: anchor, in: button)
  }

  func statusMenu() -> NSMenu {
    let menu = NSMenu()
    let restart = menu.addItem(
      withTitle: L("重启 DeskPilot"), action: #selector(restartDeskPilot), keyEquivalent: "")
    restart.target = self
    restart.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
    let quit = menu.addItem(
      withTitle: L("退出 DeskPilot"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    quit.target = NSApp
    quit.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
    return menu
  }

  // Wait outside the application so normal termination can flush statistics,
  // release shortcuts and restore pinned windows before Launch Services runs.
  nonisolated static func relaunchProcess(waitingFor pid: pid_t, bundle: URL) -> Process {
    let helper = Process()
    helper.executableURL = URL(fileURLWithPath: "/bin/sh")
    helper.arguments = [
      "-c",
      """
      i=0
      while kill -0 "$1" 2>/dev/null; do
        [ "$i" -lt 300 ] || exit 1
        /bin/sleep 0.1
        i=$((i+1))
      done
      shift
      exec "$@"
      """,
      "DeskPilot-restart", String(pid), "/usr/bin/open", bundle.path,
    ]
    helper.standardInput = FileHandle.nullDevice
    return helper
  }

  @objc func restartDeskPilot() {
    do {
      let bundle = Bundle.main.bundleURL
      guard bundle.pathExtension == "app", let executable = Bundle.main.executablePath,
        FileManager.default.isExecutableFile(atPath: executable)
      else { throw Issue(L("找不到可重新启动的 DeskPilot.app。")) }
      let helper = Self.relaunchProcess(waitingFor: getpid(), bundle: bundle)
      try helper.run()
      NSApp.terminate(nil)
    } catch {
      let alert = NSAlert()
      alert.messageText = L("无法重启 DeskPilot")
      alert.informativeText = error.localizedDescription
      alert.runModal()
    }
  }

  private func toggle(from source: QuickSource) {
    if model.pins.picker.active {
      model.pins.picker.cancel()
      return
    }
    model.refresh()
    model.statusController.close()
    if let button = status?.button { openDashboard(button, group: [], source: source) }
  }
  private func openDashboard(_ button: NSStatusBarButton, group: [Metric], source: QuickSource = .menuBar) {
    let settings = window.flatMap { w -> CGWindowID? in
      guard w.isVisible, !w.isMiniaturized, w.isOnActiveSpace else { return nil }
      return CGWindowID(exactly: w.windowNumber)
    }
    if dashboard.selection == nil || dashboard.selection?.dismissing == true {
      model.captureDashboardFront(
        settingsNumber: settings, settingsActive: NSApp.isActive && window?.isMainWindow == true,
        source: source)
    }
    dashboard.toggle(button, model: model, group: group)
  }
  func makeWindow() -> NSWindow {
    let view = Root(model: model, store: model.keys, pins: model.pins, monitors: model.monitors)
    let w = NSWindow(contentViewController: NSHostingController(rootView: view))
    w.title = "DeskPilot"
    w.titleVisibility = .hidden
    w.styleMask.insert(.fullSizeContentView)
    w.titlebarAppearsTransparent = true
    w.setContentSize(NSSize(width: 1020, height: 720))
    w.center()
    w.isReleasedWhenClosed = false
    return w
  }
  @objc private func localeChanged() {
    guard model.language == .system else { return }
    AppLanguage.refresh()
    model.objectWillChange.send()
    model.languageChanged?()
  }
  private func installMenus() {
    let bar = NSMenu()
    func menu(_ title: String) -> NSMenu {
      let item = bar.addItem(withTitle: title, action: nil, keyEquivalent: "")
      let menu = NSMenu(title: title)
      item.submenu = menu
      return menu
    }
    let app = menu("DeskPilot")
    app.addItem(
      withTitle: L("隐藏 DeskPilot"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(
      withTitle: L("退出 DeskPilot"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let edit = menu(L("编辑"))
    for (name, action, key) in [
      (L("撤销"), "undo:", "z"), (L("重做"), "redo:", "Z"), (L("剪切"), "cut:", "x"),
      (L("拷贝"), "copy:", "c"), (L("粘贴"), "paste:", "v"), (L("全选"), "selectAll:", "a"),
    ] {
      edit.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: key)
    }
    let windows = menu(L("窗口"))
    windows.addItem(
      withTitle: L("最小化"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    windows.addItem(
      withTitle: L("关闭"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    NSApp.mainMenu = bar
  }
  func show(_ page: Page) {
    model.statusController.close()
    dashboard.dismiss()
    model.page = page
    if window == nil {
      installMenus()
      window = makeWindow()
      window?.delegate = self
    }
    if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    if NSApp.isHidden { NSApp.unhide(nil) }
    if window?.isMiniaturized == true { window?.deminiaturize(nil) }
    window?.makeKeyAndOrderFront(nil)
    model.setSettingsVisible(true)
    NSApp.activate(ignoringOtherApps: true)
  }
  func windowDidChangeOcclusionState(_ notification: Notification) {
    guard let changed = notification.object as? NSWindow, changed === window else { return }
    model.setSettingsVisible(changed.isVisible && changed.occlusionState.contains(.visible))
  }
  func windowWillClose(_ notification: Notification) {
    guard let closing = notification.object as? NSWindow, closing === window else { return }
    model.setSettingsVisible(false)
    model.wheel.devices.testing = false
    model.remote.testKeys = false
    model.remote.micTest = false
    model.permissionPanel.hide()
    // Only closing settings ends the Dock session. Switching apps, minimizing
    // and temporarily hiding the window for the picker must keep it switchable.
    NSApp.setActivationPolicy(.accessory)
  }
  func applicationWillTerminate(_ notification: Notification) {
    model?.keepAwake = false
    model?.statusController.stop()
    model?.remote.stop()
    model?.remote.usage.flush()
    model?.wheel.stop()
    model?.pins.stop()
    model?.monitors.reset()
  }
}
