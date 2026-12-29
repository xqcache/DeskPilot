import CoreBluetooth
import SwiftUI

struct RemoteBattery: View {
  @ObservedObject var remote: RemoteControl
  var body: some View {
    if let v = remote.battery {
      Label(
        "\(v)%",
        systemImage: remote.charging ? "battery.100.bolt" : "battery.\(min(4,(v+12)/25)*25)"
      )
      .foregroundStyle(remote.charging || v > 20 ? Color.green : v <= 5 ? .red : .orange)
      .monospacedDigit()
    }
  }
}
struct RemoteOverview: View {
  @ObservedObject var remote: RemoteControl
  @Binding var enabled: Bool
  var open: () -> Void
  var body: some View {
    Box {
      HStack(spacing: 20) {
        Button(action: open) {
          HStack(spacing: 14) {
            PageIcon(page: .remote, size: 38)
            Caption(
              title: L("遥控器   ›"),
              note: remote.active.map { $0.display + L(" 已连接") }
                ?? (enabled ? remote.status.uiText : L("小米蓝牙遥控器 2 和 2 Pro")))
            Spacer()
            RemoteBattery(remote: remote)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
        Toggle(L("遥控器"), isOn: $enabled).toggleStyle(PilotSwitch(small: true))
      }.frame(height: 86)
    }
  }
}
struct RemoteQuick: View {
  @ObservedObject var model: Model
  @ObservedObject var remote: RemoteControl
  func open(_ index: Int) {
    remote.tab = index
    model.show(.remote)
  }
  var body: some View {
    HStack {
      Button {
        open(0)
      } label: {
        PageIcon(page: .remote, size: 24)
        Caption(
          title: remote.active?.display ?? L("遥控器"), note: remote.speaking ? L("正在采音") : remote.status.uiText)
        Spacer()
        RemoteBattery(remote: remote)
        Image(systemName: "chevron.right")
      }.buttonStyle(.plain)
      if remote.active == nil, let d = remote.saved.first {
        Button(L("重连")) { remote.connect(d) }.buttonStyle(InlineAction())
      }
    }.padding(.vertical, 7)
    if remote.active != nil {
      HStack {
        Label(L("语音输入"), systemImage: "mic")
        Spacer()
        let voice = model.remotePrefs.typing
          ? VoiceSource.preferred(model.remotePrefs.inputSource, in: remote.sources)?.name
            ?? L("语音输入") : L("纯麦克风")
        Menu {
          Button(L("语音输入")) { model.remotePrefs.typing = true }
          Button(L("纯麦克风")) { model.remotePrefs.typing = false }
          Button(L("语音设置…")) { open(2) }
        } label: {
          menuLabel(voice)
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
      }
    }
    HStack {
      Label(L("按键配置"), systemImage: "keyboard")
      Spacer()
      Menu {
        RemoteProfileChoices(model: model)
        Divider()
        Menu(L("应用范围")) {
          Button(L("跟随应用")) { remote.fixedApp = "" }
          Button(L("仅通用按键")) { remote.fixedApp = "*" }
          ForEach(model.remotePrefs.bindings.apps.keys.sorted(), id: \.self) { id in
            Button(TargetApp(id).name) { remote.fixedApp = id }
          }
        }
        Button(L("编辑按键…")) { open(1) }
      } label: {
        menuLabel(
          model.remotePrefs.profileName
            + (remote.fixedApp.isEmpty
              ? "" : " · " + (remote.fixedApp == "*" ? L("通用") : TargetApp(remote.fixedApp).name))
        )
      }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }.padding(.vertical, 6)
  }

  // Native pop-up fields do not render in a SwiftUI layerEffect.
  private func menuLabel(_ text: String) -> some View {
    HStack(spacing: 5) {
      Text(text).lineLimit(1).truncationMode(.middle)
      Image(systemName: "chevron.down").font(.caption)
    }.frame(maxWidth: 178, minHeight: 22, alignment: .trailing)
      .foregroundStyle(.primary).contentShape(Rectangle())
  }
}

struct RemoteSettings: View {
  @ObservedObject var model: Model
  @ObservedObject var remote: RemoteControl
  @State private var adding = false
  @State private var forget: RemoteDevice?
  @State private var details = false
  @State private var openingDriver = false
  @State private var sample = ""
  @State private var recording = false
  @State private var instruction = ""
  @FocusState private var input: Bool
  private var p: RemotePreferences { model.remotePrefs }
  private var prefs: Binding<RemotePreferences> { $model.remotePrefs }
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      SettingsTabs(labels: [L("设备管理"), L("按键映射"), L("语音输入"), L("高级设置"), L("使用统计")], tab: $remote.tab)
      if !remote.error.isEmpty {
        Label(remote.error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
          .textSelection(.enabled)
      }
      switch remote.tab {
      case 1: RemoteMapping(model: model, remote: remote)
      case 2: if details { diagnostics } else { voice }
      case 3: if details { drivers } else { advanced }
      case 4: RemoteUsageView(usage: remote.usage, record: $model.remotePrefs.recordUsage)
      default: devices
      }
    }.padding(.top, 8).buttonStyle(Pill(small: true)).toggleStyle(PilotSwitch())
      .onChange(of: remote.tab) { _, index in
        details = index == 3 && openingDriver
        openingDriver = false
        remote.testKeys = false
        remote.micTest = false
      }
      .onDisappear {
        remote.testKeys = false
        remote.micTest = false
      }
      .onAppear { if !model.smoke && !model.isPaused { remote.refresh() } }
      .sheet(isPresented: $adding) { RemoteSearch(remote: remote) }
      .alert(
        L("忘记此遥控器？"), isPresented: Binding(get: { forget != nil }, set: { if !$0 { forget = nil } }),
        presenting: forget
      ) { d in
        Button(L("取消"), role: .cancel) {}
        Button(L("忘记"), role: .destructive) { remote.forget(d) }
      } message: { _ in
        Text(L("仅从 DeskPilot 中移除。系统蓝牙配对将保留。"))
      }
  }
  private var devices: some View {
    let on = remote.active != nil
    let others = remote.saved.filter { $0.id != remote.active?.id }
    return VStack(alignment: .leading, spacing: 17) {
      HStack {
        VStack(alignment: .leading, spacing: 11) {
          if p.enabled {
            Label(remote.status.uiText, systemImage: "circle.fill").font(.callout).foregroundStyle(
              on ? Color.green : Color.quiet)
          }
          Text(remote.active?.display ?? L("连接小米遥控器")).font(.system(size: 22, weight: .bold))
          if on {
            HStack {
              if let modelID = remote.active?.model { Text(modelID).foregroundStyle(Color.quiet) }
              RemoteBattery(remote: remote)
              Text(remote.keyStatus.uiText).lineLimit(2).foregroundStyle(Color.quiet)
            }.font(.callout)
          } else {
            Text(L("支持小米蓝牙遥控器 2 和 2 Pro")).foregroundStyle(Color.quiet)
          }
          HStack {
            if on {
              Button(L("配置按键")) { remote.tab = 1 }.buttonStyle(Pill(primary: true))
              Button(L("断开连接")) { remote.disconnect() }
              Menu {
                Button(L("忘记设备…"), role: .destructive) { forget = remote.active }
              } label: {
                Image(systemName: "ellipsis")
              }.menuStyle(.borderlessButton).fixedSize()
              if !remote.keysReady { Button(L("重试按键")) { remote.attachKeys() } }
            } else {
              Button(L("添加遥控器"), systemImage: "plus") {
                model.remotePrefs.enabled = true
                adding = true
              }.buttonStyle(Pill(primary: true))
            }
          }.padding(.top, 4)
        }.padding(.leading, 28)
        Spacer()
        ZStack {
          ForEach(1...4, id: \.self) { n in
            Circle().stroke(Color.action.opacity(0.11)).frame(
              width: CGFloat(n * 72), height: CGFloat(n * 72))
          }
          Handset(device: remote.illustratedDevice, selected: nil, held: []) { _ in }
            .allowsHitTesting(false).scaleEffect(0.68).rotationEffect(.degrees(14)).offset(y: 55)
        }.frame(width: 256, height: 185)
      }.frame(height: 190).background(
        LinearGradient(
          colors: [.indigo.opacity(0.08), .blue.opacity(0.16)], startPoint: .leading,
          endPoint: .trailing)
      ).clipShape(RoundedRectangle(cornerRadius: 16))
      HStack {
        Text(on ? L("其他已保存的设备") : L("已保存的设备")).font(.sectionTitle)
        Spacer()
        Button(L("添加设备"), systemImage: "plus") {
          model.remotePrefs.enabled = true
          adding = true
        }
      }
      Box {
        if others.isEmpty {
          Text(on ? L("暂无其他设备。") : L("连接后会自动保存在这台 Mac 上。")).foregroundStyle(Color.quiet).padding(
            .vertical, 22)
        }
        ForEach(others) { device in
          HStack(spacing: 14) {
            PageIcon(page: .remote, size: 32)
            Caption(
              title: device.display, note: device.detail + L("  ·  未连接"))
            Spacer()
            Button(L("连接")) {
              model.remotePrefs.enabled = true
              remote.connect(device)
            }
            Menu {
              Button(L("忘记设备…"), role: .destructive) { forget = device }
            } label: {
              Image(systemName: "ellipsis")
            }.menuStyle(.borderlessButton).fixedSize()
          }.frame(minHeight: 69)
        }
      }
      Text(L("连接选项")).font(.sectionTitle)
      Box {
        Setting(L("自动重连上次使用的遥控器")) { Toggle(L("自动重连"), isOn: prefs.reconnect) }
        Hairline()
        Setting(L("低电量提醒")) {
          Choice(L("电量"), prefs.lowBattery, [0, 5, 10, 15, 20]) { $0 == 0 ? L("关闭") : L("电量降至 \($0)%") }
        }
      }
      if p.enabled && !CGPreflightListenEventAccess() && !model.smoke {
        Button(L("请求输入监控权限")) { if !CGRequestListenEventAccess() { model.settings("ListenEvent") } }
      }
    }
  }
  private var mode: some View {
    Picker("", selection: prefs.typing) {
      Text(L("语音输入")).tag(true)
      Text(L("纯麦克风")).tag(false)
    }
    .labelsHidden().pickerStyle(.segmented).frame(width: 209)
  }
  private var voice: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack(spacing: 14) {
        Badge(symbol: "mic.fill", color: .indigo, size: 42)
        Caption(
          title: LoopDevice.selected(p.microphone, in: remote.devices)?.name ?? L("未找到虚拟麦克风"),
          note: remote.speaking ? L("正在采音") : L("按住遥控器语音键说话，松开后结束。"))
        Spacer()
        VoiceWave(meter: remote.voice.meter).frame(width: 235, height: 60)
      }.padding(.horizontal, 24).frame(height: 114).background(
        LinearGradient(
          colors: [.blue.opacity(0.1), .purple.opacity(0.15)], startPoint: .leading,
          endPoint: .trailing), in: RoundedRectangle(cornerRadius: 16))
      Setting(L("语音模式"), 38) { mode }
      Box {
        if p.typing {
          Setting(L("目标输入法"), 65) {
            Choice(L("目标输入法"), prefs.inputSource, [""] + remote.sources.map(\.id), width: 200) { id in
              id.isEmpty ? L("微信输入法（自动）") : remote.sources.first { $0.id == id }?.name ?? L("不可用")
            }
          }
          Hairline()
          Setting(L("按住说话快捷键"), 65) {
            Text(p.shortcut.label).font(.system(.body, design: .rounded)).padding(.horizontal, 10)
              .padding(.vertical, 5).background(Color.soft, in: RoundedRectangle(cornerRadius: 6))
            Menu(L("更改")) {
              ForEach([63, 55, 54, 58, 61], id: \.self) { code in
                Button(Combo(code, 0).label) { model.remotePrefs.shortcut = Combo(code, 0) }
              }
              Button(L("录制其他按键…")) { recording = true }
            }.fixedSize()
          }
          Hairline()
        }
        Setting(L("虚拟麦克风"), 65) {
          Choice(L("麦克风"), prefs.microphone, [""] + remote.devices.map(\.id), width: 200) { id in
            id.isEmpty ? L("自动选择") : remote.devices.first { $0.id == id }?.name ?? L("设备不可用")
          }
          Button(L("管理")) {
            openingDriver = true
            remote.tab = 3
          }
        }
      }
      Box {
        HStack(spacing: 16) {
          Caption(title: L("显示 DeskPilot 录音浮窗"), note: L("可拖动浮窗，双击复位。两种语音模式分别记住开关。"))
          Spacer()
          Button(L("预览")) { remote.voice.preview(typing: p.typing) }.buttonStyle(InlineAction())
          Toggle(L("显示 DeskPilot 录音浮窗"), isOn: prefs.showVoiceOverlay).labelsHidden()
        }.frame(minHeight: 66)
      }
      HStack {
        Text(p.typing ? L("请在输入法中选择相同的麦克风和快捷键。") : L("只传输音频，不切换输入法或发送快捷键。")).font(.callout)
          .foregroundStyle(Color.quiet)
        Spacer()
        Button(L("语音诊断"), systemImage: "waveform.path.ecg") { details = true }
      }
    }.sheet(isPresented: $recording) {
      InputRecorder(recording: $model.recordingInput) { model.remotePrefs.shortcut = $0 }
    }
  }
  private func detailHeader(_ title: String) -> some View {
    HStack {
      Button(remote.tab == 2 ? L("语音输入") : L("高级设置"), systemImage: "chevron.left") {
        details = false
        remote.micTest = false
      }.buttonStyle(InlineAction())
      Text(title).font(.sectionTitle).padding(.leading, 16)
      Spacer()
      Button(L("重新检测"), systemImage: "arrow.clockwise") { remote.refresh() }
    }
  }
  private var diagnostics: some View {
    let device = LoopDevice.selected(p.microphone, in: remote.devices)
    let source = VoiceSource.preferred(p.inputSource, in: remote.sources)
    let rows: [(String, String, Bool)] = [
      (L("蓝牙连接"), remote.active?.display ?? remote.status.uiText, remote.active != nil),
      (L("遥控器按键"), remote.keyStatus.uiText, remote.keysReady),
      (L("音频接收"), remote.received ? L("已收到语音数据") : L("请按住语音键"), remote.received),
      (L("音频解码"), remote.decoded ? L("16 kHz · 单声道") : L("等待数据"), remote.decoded),
      (L("虚拟麦克风"), device?.name ?? L("未找到"), device != nil),
      (
        L("目标输入法"), source?.name ?? (p.switchIME && p.typing ? L("未找到") : L("使用当前输入法")),
        source != nil || !p.switchIME || !p.typing
      ),
    ]
    return VStack(alignment: .leading, spacing: 15) {
      detailHeader(L("语音诊断"))
      Box {
        ForEach(rows.indices, id: \.self) { i in
          let r = rows[i]
          Setting(r.0, 49) {
            Text(r.1).font(.callout).foregroundStyle(Color.quiet)
            Image(systemName: r.2 ? "checkmark.circle.fill" : "circle.dotted").foregroundStyle(
              r.2 ? Color.green : Color.orange)
          }
          if i != rows.count - 1 { Hairline() }
        }
      }
      Box {
        HStack {
          Text(L("语音快捷键")).font(.sectionTitle)
          Spacer()
          Button(remote.micTest ? L("结束麦克风测试") : L("测试麦克风")) { remote.micTest.toggle() }
          Button(L("测试语音输入")) {
            remote.micTest = false
            input = true
          }.buttonStyle(Pill(primary: true, small: true)).disabled(!p.typing)
        }.padding(.vertical, 13)
        Text(remote.micTest ? L("按住语音键查看解码音量。此处不验证应用采音，也不发送输入法快捷键。") : L("按住遥控器语音键，在测试框内确认识别结果。")).foregroundStyle(
          Color.quiet
        ).font(.callout)
        HStack {
          TextField(L("识别结果会显示在这里"), text: $sample).focused($input).textFieldStyle(.roundedBorder)
          VoiceWave(meter: remote.voice.meter).frame(width: 120, height: 28)
        }.padding(.vertical)
      }
    }
  }
  private var advanced: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(L("按键处理")).font(.sectionTitle)
      Box {
        Setting(L("接管模式"), 60) {
          Picker("", selection: prefs.exclusive) {
            Text(L("独占模式")).tag(true)
            Text(L("兼容模式")).tag(false)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 210)
        }
        Text(p.exclusive ? L("仅接管小米遥控器。系统不允许独占时自动使用兼容模式。") : L("保留普通按键的系统行为。语音键会单独处理，避免打断语音输入。")).font(
          .callout
        )
        .foregroundStyle(Color.quiet).padding(.bottom, 12)
        Hairline()
        Setting(L("语音输入时自动切换输入法")) { Toggle(L("自动切换"), isOn: prefs.switchIME) }
      }
      HStack {
        Text(L("按键响应")).font(.sectionTitle)
        Spacer()
        Button(L("恢复默认")) {
          var next = p
          next.doubleMS = 250
          next.holdMS = 450
          next.startMS = 350
          next.intervalMS = 80
          model.remotePrefs = next
        }.buttonStyle(InlineAction())
      }
      Box {
        delay(L("双击间隔"), prefs.doubleMS, 150...600)
        Hairline()
        delay(L("长按触发时间"), prefs.holdMS, 250...1500)
        Hairline()
        delay(L("首次连发等待"), prefs.startMS, 200...1200)
        Hairline()
        delay(L("持续连发间隔"), prefs.intervalMS, 40...400)
      }
      Box {
        Setting(L("虚拟麦克风驱动"), 60) {
          Button(L("管理驱动"), systemImage: "chevron.right") { details = true }.buttonStyle(InlineAction())
        }
      }
    }
  }
  private func delay(_ text: String, _ value: Binding<Int>, _ bounds: ClosedRange<Double>)
    -> some View
  {
    Setting(text, 46) {
      Slider(
        value: Binding(
          get: { Double(value.wrappedValue) },
          set: { value.wrappedValue = Int(($0 / 10).rounded()) * 10 }), in: bounds
      ).frame(maxWidth: 350)
      Text(L("\(value.wrappedValue) 毫秒")).monospacedDigit().frame(width: 90, alignment: .trailing)
    }
  }
  private var installedVersion: String? {
    let url = URL(
      fileURLWithPath: "/Library/Audio/Plug-Ins/HAL/DeskPilotMic.driver/Contents/Info.plist")
    guard let data = try? Data(contentsOf: url),
      let info = (try? PropertyListSerialization.propertyList(from: data, format: nil))
        as? [String: Any],
      info["CFBundleIdentifier"] as? String == LoopDevice.own
    else { return nil }
    return info["CFBundleShortVersionString"] as? String
  }
  private var drivers: some View {
    VStack(alignment: .leading, spacing: 16) {
      detailHeader(L("虚拟麦克风驱动"))
      Box {
        HStack(spacing: 16) {
          Badge(symbol: "mic.fill", color: .indigo, size: 58)
          Caption(title: "DeskPilot Mic", note: L("将遥控器作为输入设备，供输入法或会议应用使用。"))
          Spacer()
          if let version = installedVersion {
            Button(L("检查更新")) {
              instruction =
                version.compare("1.0.1", options: .numeric) == .orderedAscending
                ? L("已安装 v\(version)，可用本地安装包更新至 v1.0.1。")
                : L("已安装 v\(version)，无需更新。本次仅与随附版本 v1.0.1 比较。")
            }
            Button(L("重新安装…")) { package(false) }
          } else {
            Button(L("安装驱动…")) { package(false) }
          }
        }.frame(minHeight: 112)
      }
      Text(L("可用的虚拟麦克风")).font(.sectionTitle)
      Box {
        if remote.devices.isEmpty { Text(L("尚未检测到兼容设备。安装驱动后请重新启动 Mac。")).padding(.vertical, 22) }
        ForEach(remote.devices) { d in
          Setting(d.name, 64) {
            if LoopDevice.selected(p.microphone, in: remote.devices) == d {
              Label(L("使用中"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
              Button(L("使用此设备")) { model.remotePrefs.microphone = d.id }
            }
          }
        }
      }
      if installedVersion != nil {
        Box {
          Setting(L("卸载 DeskPilot Mic")) { Button(L("卸载驱动…"), role: .destructive) { package(true) } }
        }
      }
      Text(instruction.isEmpty ? L("系统安装器将请求管理员授权。此操作不改动其他音频设备。") : instruction).foregroundStyle(
        Color.quiet
      ).textSelection(.enabled)
    }
  }
  private func package(_ uninstall: Bool) {
    let name = uninstall ? "Uninstall-DeskPilotMic.pkg" : "DeskPilotMic.pkg"
    let folder = Bundle.main.bundleURL.deletingLastPathComponent()
    let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil) ?? []
    let candidates =
      [folder, folder.appendingPathComponent("Optional")]
      + volumes.filter { $0.lastPathComponent.hasPrefix("DeskPilot ") }.map {
        $0.appendingPathComponent("Optional")
      }
    let panel = NSOpenPanel()
    panel.title = L("选择官方构建的 \(name)")
    panel.allowedContentTypes = [.init(filenameExtension: "pkg")!]
    panel.directoryURL =
      candidates.first {
        FileManager.default.isReadableFile(atPath: $0.appendingPathComponent(name).path)
      } ?? folder
    panel.nameFieldStringValue = name
    instruction = L("请从 DeskPilot 安装镜像或本地构建目录选择 \(name)，确认来源后再安装。")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    guard url.lastPathComponent == name else {
      instruction = L("请选择 \(name)。")
      return
    }
    instruction = NSWorkspace.shared.open(url) ? L("请在系统安装器中确认操作，完成后重新启动 Mac。") : L("打开安装包失败。")
  }
}

struct RemoteSearch: View {
  @ObservedObject var remote: RemoteControl
  @Environment(\.dismiss) var dismiss
  @State private var selection: RemoteDevice?
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        PageIcon(page: .remote, size: 36)
        Text(L("添加遥控器")).font(.title2.bold())
        Spacer()
        Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Caption(title: L("让遥控器靠近 Mac"), note: L("按任意键唤醒已配对的遥控器。新设备请先在系统蓝牙设置中配对。")).padding(18).frame(
        maxWidth: .infinity, alignment: .leading
      ).background(Color.action.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
      HStack {
        Text(L("附近的设备")).font(.sectionTitle)
        Spacer()
        if remote.scanning { ProgressView().controlSize(.small) }
        Button(L("系统蓝牙设置")) {
          if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
          }
        }
      }
      ScrollView {
        VStack {
          ForEach(remote.nearby) { d in
            Button {
              selection = d
            } label: {
              HStack {
                PageIcon(page: .remote, size: 32)
                Caption(title: d.display, note: d.detail)
                Spacer()
                if d == selection {
                  Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.action)
                }
              }.padding(11).background(
                d == selection ? Color.action.opacity(0.09) : Color.soft,
                in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain)
          }
          if remote.nearby.isEmpty {
            Text(remote.scanning ? L("正在搜索…") : L("没有发现新设备，请检查蓝牙权限和配对状态。")).foregroundStyle(Color.quiet)
              .padding()
          }
        }
      }.frame(height: 155)
      HStack {
        Button(L("重新扫描"), systemImage: "arrow.clockwise") {
          selection = nil
          remote.search()
        }
        Spacer()
        Button(L("连接")) {
          if let d = selection {
            remote.connect(d)
            dismiss()
          }
        }.disabled(selection == nil).buttonStyle(Pill(primary: true))
      }
    }.padding(25).frame(width: 486).background(Color.paper).onAppear { remote.search() }.onDisappear
    { remote.cancelSearch() }
  }
}
