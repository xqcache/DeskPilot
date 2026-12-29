import SwiftUI

// Offline previews exercise the production views with a separate rule store and
// no global input hooks, display writes, screen capture or automation requests.
extension Pilot {
  private func savePreview(_ window: NSWindow, name: String) {
    guard let view = window.contentView else { return }
    view.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
    view.cacheDisplay(in: view.bounds, to: image)
    let url = URL(fileURLWithPath: CommandLine.arguments.last!).appending(path: name + ".png")
    try! image.representation(using: .png, properties: [:])!.write(to: url)
  }
  private func previewWindow(_ content: AnyView, dark: Bool) -> NSWindow {
    let root = content.environment(\.colorScheme, dark ? .dark : .light)
    let view = NSHostingView(rootView: root)
    let w = NSWindow(
      contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: [.borderless],
      backing: .buffered, defer: false)
    w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    w.contentView = view
    return w
  }
  func render() {
    guard model.smoke else { return }
    let w = makeWindow()
    window = w
    let m = model!
    m.barPrefs.enabled = Set(Metric.allCases)
    var sample = EnergyHistory()
    let cal = Calendar.current
    let now = Date()
    for i in 0..<21 {
      guard let d = cal.date(byAdding: .day, value: -i, to: now) else { continue }
      for hour in 0...21 {
        guard let start = cal.date(bySettingHour: hour, minute: 0, second: 0, of: d), start < now
        else { continue }
        let watts = Double(18 + ((hour * 19 + i * 11) % 36) + (i % 4) * 6)
        let seconds = min(3600, now.timeIntervalSince(start))
        let kWh = seconds * watts / 3_600_000
        sample.add(
          EnergyDay(
            seconds: seconds, kWh: kWh, cost: 0.6 * kWh, pricedSeconds: seconds,
            peakWatts: watts + 28), hour: start)
      }
    }
    m.barPrefs.tariff = EnergyTariff(flat: 0.6)
    m.barPrefs.recordEnergy = true
    m.statusController.preview(.example, energy: sample)
    m.prefs.mouse = true
    m.prefs.zoom = true
    m.prefs.pin = true
    m.prefs.side = true
    m.remotePrefs.enabled = true
    m.remotePrefs.recordUsage = true
    m.remote.usage.setRecording(true)
    let demo = RemoteDevice(id: UUID(), name: L("小米蓝牙语音遥控器"), modelNumber: "RC003")
    m.remote.active = demo
    m.remote.saved = [demo, RemoteDevice(id: UUID(), name: "Xiaomi Bluetooth Remote 2")]
    m.remote.keyStatus = "已接入"
    m.remote.keysReady = true
    m.remote.status = "已连接"
    m.remote.battery = 86
    let examples = [
      BatteryReport(device: BatteryDevice(id: "demo-remote", name: L("蓝牙遥控器")), level: 86),
      BatteryReport(device: BatteryDevice(id: "demo-mouse", name: L("无线鼠标")), level: 67),
    ]
    m.statusController.batteries.example(examples)
    m.barPrefs.devices = examples.map { $0.device }
    let disks = [
      DriveReport(device: DriveDevice(id: "demo-internal", name: "Mac SSD", external: false),
        size: 1_000_000_000_000, temperature: 41, healthy: true, free: 620_000_000_000, capacity: 1_000_000_000_000),
      DriveReport(device: DriveDevice(id: "demo-external", name: "USB-C SSD", external: true),
        size: 2_000_000_000_000, temperature: 45, healthy: true, free: 540_000_000_000, capacity: 2_000_000_000_000),
    ]
    m.barPrefs.drives = disks.map(\.device)
    m.statusController.drives.example(disks)
    for offset in [1, 2, 8, 21, 390] {
      guard let date = UsagePeriod.calendar.date(byAdding: .day, value: -offset, to: Date()) else {
        continue
      }
      for _ in 0..<23 {
        m.remote.usage.voice(samples: 16000 * 27, started: date)
        m.remote.usage.press([.voice, .ok, .down, .quieter], at: date)
      }
    }
    for i in 0..<12 {
      m.remote.usage.voice(samples: 16000 * 33, started: Date())
      m.remote.usage.press([.voice])
      if i < 6 { m.remote.usage.press([.ok, .up]) }
      if i < 3 { m.remote.usage.press([.louder, .back, .home]) }
    }
    m.remote.devices = [LoopDevice(id: LoopDevice.own, name: "DeskPilot Mic", device: 0)]
    m.remotePrefs.addProfile(L("演示"))
    m.remotePrefs.addProfile(L("影音"))
    m.remotePrefs.bindings.apps["com.apple.Safari"] = [:]
    m.prefs.exceptions = ["com.apple.Preview", "com.apple.Notes"]
    m.prefs.migrateMouse()
    m.wheel.devices.connected = [
      MouseDevice(
        id: "1133:45108", name: "MX Master 3S", transport: "Bluetooth",
        buttons: [0, 1, 2, 3, 4, 1010, 1011, 1012, 1013], battery: 82)
    ]
    m.mouseConfig.remembered["1133:45108"] = "MX Master 3S"
    m.front = TargetApp("com.apple.Safari")
    if AppLanguage.current == .english { m.front?.name = "Safari" }
    m.screenPreflight = true
    m.access = true
    m.extensionOn = true
    m.monitors.list = [
      Monitors.Display(
        id: 1, name: L("外接显示器"), maxBright: 100, maxVolume: 100, brightness: 72, volume: 36,
        software: false), Monitors.Display(id: 2, name: "macrdp", dim: 94),
    ]
    let example = Rule.defaults()[0]
    let shell = Rule(
      name: L("打开项目目录"), combo: Combo(35, Combo.ctrl | Combo.opt), kind: .shell,
      script: L("# 在访达中打开项目目录\nopen \"$HOME/Workspace/projects\""))
    let script = Rule(
      name: L("播放或暂停音乐"), combo: Combo(46, Combo.cmd | Combo.opt), kind: .appleScript,
      script: "tell application \"Music\"\n    playpause\nend tell")
    let group = MenuEntry.defaults[2]
    let sessions = [
      EditSession(item: MenuEntry(name: example.name, rule: example), finder: false),
      EditSession(item: MenuEntry(name: shell.name, rule: shell), finder: false),
      EditSession(item: MenuEntry(name: script.name, rule: script), finder: false),
      EditSession(item: MenuEntry.defaults[4]),
      EditSession(item: group),
      EditSession(
        item: MenuEntry(
          name: L("在编辑器中打开"), rule: Rule(kind: .shell, script: "open -a \"Visual Studio Code\" \"$@\"")
        )),
      EditSession(item: MenuEntry(name: L("苹果脚本"), rule: script)),
      EditSession(
        item: MenuEntry(name: L("内置动作"), rule: Rule(kind: .builtin, builtin: .pin)), finder: false),
      EditSession(item: MenuEntry.defaults[0]),
      EditSession(item: .copyPath),
    ]
    var shots: [(String, () -> NSWindow)] = []
    for dark in [false, true] {
      let suffix = dark ? "-dark" : ""
      for group in m.barPrefs.groups + [[Metric.upload], [Metric.download]] {
        shots.append(
          (
            "Status-" + StatusController.key(group) + suffix,
            {
              self.previewWindow(
                AnyView(
                  MetricPopover(feed: m.statusController, group: group, interval: 2, open: {})),
                dark: dark)
            }
          ))
      }
      for i in 0...4 {
        shots.append(
          (
            "Remote-\(i)" + suffix,
            {
              w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
              m.page = .remote
              m.remote.tab = i
              return w
            }
          ))
      }
      for page in Page.allCases {
        shots.append(
          (
            page.rawValue + suffix,
            {
              w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
              m.remote.tab = 0
              m.page = page
              return w
            }
          ))
      }
      for height: CGFloat in [560, 1100] {
        shots.append(("Controls-\(Int(height))" + suffix, {
          let selection = DashboardSelection([])
          selection.extras = true
          let view = Quick(model: m, pins: m.pins, monitors: m.monitors,
            available: CGSize(width: 900, height: height), selection: selection)
          return self.previewWindow(AnyView(view), dark: dark)
        }))
      }
      shots.append(
        (
          "Quick-" + (dark ? "dark" : "light"),
          {
            self.previewWindow(
              AnyView(Quick(model: m, pins: m.pins, monitors: m.monitors)), dark: dark)
          }
        ))
      shots.append(
        (
          "默认打开方式" + suffix,
          {
            let view = Root(
              model: m, store: m.keys, pins: m.pins, monitors: m.monitors, finderTab: 1)
            m.page = .finder
            return self.previewWindow(AnyView(view.frame(width: 1020, height: 720)), dark: dark)
          }
        ))
      if let item = FileAssociation.list(custom: [], current: DefaultAppClient.system.current)
        .first(where: { $0.suffixes.contains("md") })
      {
        shots.append(
          (
            "更改默认应用" + suffix,
            {
              let view = DefaultAppPicker(
                edit: AssociationEdit(rows: [item]), client: .system, remove: {},
                onChange: { _, _ in })
              return self.previewWindow(AnyView(view.background(Color.canvas)), dark: dark)
            }
          ))
      }
      let pictures = FileAssociation.list(custom: [], current: DefaultAppClient.system.current)
        .filter(ExtensionGroup.images.includes)
      shots.append(
        (
          "图片分组" + suffix,
          {
            let view = DefaultAppsSettings(group: .images)
              .frame(width: 738, height: 580, alignment: .topLeading).clipped().padding(20)
              .font(.system(size: 14)).foregroundStyle(Color.textInk).background(Color.canvas)
            return self.previewWindow(AnyView(view), dark: dark)
          }
        ))
      shots.append(
        (
          "批量设置默认应用" + suffix,
          {
            let view = DefaultAppPicker(
              edit: AssociationEdit(rows: pictures, group: .images), client: .system, remove: {},
              onChange: { _, _ in })
            return self.previewWindow(AnyView(view.background(Color.canvas)), dark: dark)
          }
        ))
      shots.append(
        (
          "添加后缀" + suffix,
          {
            let view = AddExtensions(
              initial: ".md, .plist, .PLIST", existing: pictures, onAdd: { _, _ in })
            return self.previewWindow(AnyView(view.background(Color.canvas)), dark: dark)
          }
        ))
      for (i, label) in [
        "设备管理", "滚动设置", "滚动来缩放", "按键映射", "鼠标手势", "应用配置", "鼠标高级设置", "鼠标统计", "侧视映射", "鼠标快捷面板",
      ].enumerated() {
        shots.append(
          (
            label + suffix,
            {
              if i == 9 {
                let v = MouseQuick(model: m, devices: m.wheel.devices, back: {}).frame(width: 362)
                  .padding(16).background(Color.canvas)
                return self.previewWindow(AnyView(v), dark: dark)
              }
              let scope = MouseScope(
                model: "1133:45108", app: i == 3 || i == 5 || i == 8 ? "com.microsoft.VSCode" : "")
              let root = MouseSettings(
                model: m, devices: m.wheel.devices, batteries: m.wheel.devices.batteries,
                tab: i == 8 ? 3 : i, scope: scope,
                selected: i == 8 ? 3 : 2, layout: i == 8 ? 1 : 0
              )
              .frame(width: 738, height: 580, alignment: .topLeading).padding(20)
              .font(.system(size: 14)).foregroundStyle(Color.textInk).background(Color.canvas)
              return self.previewWindow(AnyView(root), dark: dark)
            }
          ))
      }
      shots.append(
        (
          "MenuSymbols" + suffix,
          {
            self.previewWindow(
              AnyView(MenuSymbols(selected: "star") { _ in }.background(Color.paper)), dark: dark)
          }
        ))
      for (i, session) in sessions.enumerated() {
        shots.append(
          (
            "Editor-\(i+1)" + suffix,
            {
              let editor = Editor(
                store: m.keys, runner: m.keys.runner, model: m, item: session.item,
                finder: session.finder)
              return self.previewWindow(AnyView(editor), dark: dark)
            }
          ))
      }
    }
    if let app = PermissionApp() {
      shots.append(("拖动浮窗", { m.permissionPanel.makePanel(app) }))
    }
    if ProcessInfo.processInfo.environment["DESKPILOT_GALLERY_PREVIEW"] == "1" {
      let pages: [(String, [Metric])] = [
        ("overview", [.cpu]), ("main", []), ("more", []), ("order", []),
        ("cpu", [.cpu]), ("gpu", [.gpu]), ("memory", [.memory]), ("disk", [.disk]),
        ("upload-download", [.upload, .download]), ("power", [.power]), ("cost", [.cost]),
        ("cpuTemp", [.cpuTemp]), ("gpuTemp", [.gpuTemp]),
      ]
      for dark in [false, true] {
        for (name, group) in pages {
          shots.append(("Quick-" + name + (dark ? "-dark" : ""), {
            let selection = DashboardSelection(group)
            selection.extras = name == "more"
            selection.editingModules = name == "order"
            let quick = Quick(model: m, pins: m.pins, monitors: m.monitors,
              available: CGSize(width: 900, height: 1180), selection: selection).fixedSize()
            if name == "overview" {
              let images = StatusController.images(history: .example, preferences: m.barPrefs)
              let hero = VStack(spacing: 12) {
                HStack(spacing: 0) {
                  Image(nsImage: DeskMark.menu).renderingMode(.template).frame(width: 32)
                  ForEach(images.indices, id: \.self) { i in
                    Image(nsImage: images[i]).renderingMode(.original).padding(.horizontal, 3)
                  }
                }.foregroundStyle(Color.textInk).frame(width: 753, height: 36)
                  .background(Color.paper, in: RoundedRectangle(cornerRadius: 10))
                quick
              }.fixedSize()
              return self.previewWindow(AnyView(hero), dark: dark)
            }
            return self.previewWindow(AnyView(quick), dark: dark)
          }))
        }
      }
    }
    if ProcessInfo.processInfo.environment["DESKPILOT_DASHBOARD_PREVIEW"] == "1" {
      shots = [("Dashboard", { self.previewWindow(AnyView(Quick(model: m, pins: m.pins, monitors: m.monitors, selected: [.cpu]).fixedSize()), dark: true) })]
    }
    if ProcessInfo.processInfo.environment["DESKPILOT_MOUSE_PREVIEW"] == "1" {
      shots.removeAll { entry in
        ![
          "概览", "滚动设置", "滚动来缩放", "鼠标增强", "鼠标手势", "应用配置", "按键映射", "侧视映射", "设备管理", "鼠标统计", "鼠标快捷面板",
          "鼠标高级设置", "菜单栏增强",
        ].contains(entry.0.replacingOccurrences(of: "-dark", with: ""))
      }
    }
    if let requested = ProcessInfo.processInfo.environment["DESKPILOT_PREVIEW_ONLY"] {
      let names = Set(requested.split(separator: ",").map(String.init))
      shots.removeAll { !names.contains($0.0) }
    }
    func next(_ i: Int) {
      guard i < shots.count else {
        NSApp.terminate(nil)
        return
      }
      let (name, make) = shots[i]
      let window = make()
      DispatchQueue.main.asyncAfter(deadline: .now() + (name.hasPrefix("Quick-") || name.hasPrefix("Controls-") || name == "Dashboard" ? 0.72 : 0.13)) {
        self.savePreview(window, name: name)
        next(i + 1)
      }
    }
    next(0)
  }
}
