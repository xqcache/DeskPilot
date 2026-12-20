import ServiceManagement
import SwiftUI

struct ProjectLinks: View {
  static let repositories = [
    "MonitorControl/MonitorControl", "alphaArgon/ScrollToZoom", "Caldis/Mos", "lihaoyun6/Topit",
    "HD838A/remote-mic-app",
  ].map { URL(string: "https://github.com/\($0)")! }

  var body: some View {
    HStack(spacing: 24) {
      ForEach(Self.repositories, id: \.self) { url in
        Link(destination: url) {
          HStack(spacing: 4) {
            Text(url.lastPathComponent == "remote-mic-app" ? "SayAll" : url.lastPathComponent)
            Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
              .accessibilityHidden(true)
          }
          .frame(minHeight: 28).contentShape(Rectangle())
        }
        .accessibilityLabel("\(url.lastPathComponent) 的 GitHub 仓库")
        .help(url.absoluteString)
      }
    }.buttonStyle(.link).font(.system(size: 14, weight: .medium))
  }
}

struct Root: View {
  @ObservedObject var model: Model
  @ObservedObject var store: Store
  @ObservedObject var pins: Pins
  @ObservedObject var monitors: Monitors
  @State var query = ""
  @State var previous = [Page]()
  @State var next = [Page]()
  @State var quick = false
  @State var finderTab = 0
  private var editingDefaults: Bool { page == .finder && finderTab == 1 }
  var page: Page { model.page }
  private var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版"
  }
  @Environment(\.colorScheme) var scheme
  var body: some View {
    HStack(spacing: 0) {
      sidebar.frame(width: 212)
      Color.strokeLine.frame(width: 1)
      VStack(spacing: 0) {
        toolbar
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            HStack {
              Text(page.rawValue).font(.system(size: 25, weight: .bold))
              Spacer()
              if page == .status {
                Text("刷新间隔").font(.system(size: 13)).foregroundStyle(Color.quiet)
                Picker("刷新间隔", selection: $model.barPrefs.interval) {
                  ForEach([1, 2, 5], id: \.self) { Text("\($0) 秒").tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 174)
              }
              if Page.modules.contains(page), !editingDefaults {
                let binding = model.enabled(page)
                Text(binding.wrappedValue ? "已启用" : "已关闭").foregroundStyle(Color.quiet).font(
                  .system(size: 13))
                Toggle("启用" + page.rawValue, isOn: binding).toggleStyle(PilotSwitch())
              }
            }.frame(height: 55)
            if !model.message.isEmpty {
              Text(model.message).foregroundStyle(.orange).padding(.vertical, 8).textSelection(
                .enabled)
            }
            if !model.smoke, !editingDefaults, let issue = problem(page) {
              warning(issue).padding(.vertical, 8)
            }
            content
          }.frame(maxWidth: 850, alignment: .leading).padding(.horizontal, 34).padding(.bottom, 25)
            .frame(maxWidth: .infinity)
        }.id(page)
      }.background(Color.canvas)
    }.font(.system(size: 14)).foregroundStyle(Color.textInk).tint(Color.action)
      .frame(minWidth: 970, minHeight: 600).ignoresSafeArea()
      .onChange(of: page) { _, page in
        quick = false
        if page == .privacy || page == .finder { model.refreshFinder() }
      }
  }
  var toolbar: some View {
    HStack(spacing: 15) {
      Button {
        if let p = previous.popLast() {
          next.append(page)
          model.page = p
        }
      } label: {
        Image(systemName: "chevron.left").frame(width: 20, height: 26)
      }.disabled(previous.isEmpty).help("后退")
      Button {
        if let p = next.popLast() {
          previous.append(page)
          model.page = p
        }
      } label: {
        Image(systemName: "chevron.right").frame(width: 20, height: 26)
      }.disabled(next.isEmpty).help("前进")
      Spacer()
      Button {
        model.prefs.theme = scheme == .dark ? "浅色" : "深色"
      } label: {
        Image(systemName: scheme == .dark ? "moon.fill" : "sun.max.fill")
          .font(.system(size: 16, weight: .medium))
          .foregroundStyle(
            scheme == .dark ? Color.white : Color(red: 0.80, green: 0.39, blue: 0.02)
          )
          .frame(width: 24, height: 26).contentShape(Rectangle())
      }.buttonStyle(.plain).focusEffectDisabled()
        .accessibilityLabel(scheme == .dark ? "切换到浅色外观" : "切换到深色外观")
        .help(scheme == .dark ? "切换到浅色外观" : "切换到深色外观")
      Button("快捷面板", systemImage: "switch.2") {
        model.refresh()
        quick.toggle()
      }.buttonStyle(Pill(small: true))
        .popover(isPresented: $quick) {
          Quick(model: model, pins: pins, monitors: monitors, dismissQuick: { quick = false })
        }
    }.buttonStyle(.plain).foregroundStyle(Color.quiet).padding(.horizontal, 34).frame(height: 57)
  }
  func go(_ p: Page) {
    if p != page {
      previous.append(page)
      next = []
      model.page = p
    }
  }
  func section(_ pages: [Page], _ heading: String = "") -> some View {
    let found = pages.filter {
      query.isEmpty
        || ($0.rawValue + " " + $0.symbol + " " + keywords($0)).localizedCaseInsensitiveContains(
          query)
    }
    return VStack(alignment: .leading, spacing: 4) {
      if !heading.isEmpty && !found.isEmpty {
        Text(heading).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet).padding(
          .leading, 14
        ).padding(.top, 7).padding(.bottom, 2)
      }
      ForEach(found) { p in
        Button {
          go(p)
        } label: {
          HStack(spacing: 12) {
            PageIcon(page: p)
            Text(p.rawValue).font(.system(size: 14, weight: p == page ? .semibold : .regular))
              .foregroundStyle(p == page ? Color.action : Color.textInk)
            Spacer(minLength: 0)
            if p == .privacy && !model.smoke && Page.modules.contains(where: { problem($0) != nil })
            {
              Circle().fill(.orange).frame(width: 7, height: 7)
            }
          }.padding(.horizontal, 12).frame(height: 32).contentShape(Rectangle())
        }.buttonStyle(.plain)
          .background {
            if page == p {
              RoundedRectangle(cornerRadius: 12).fill(Color.paper).shadow(
                color: .black.opacity(0.06), radius: 3, y: 1)
            }
          }
          .modifier(NavigationHover(selected: page == p, cornerRadius: 12))
          .accessibilityAddTraits(page == p ? .isSelected : [])
      }
    }
  }
  var sidebar: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 7) {
        AppMark(size: 44)
        Text("DeskPilot").font(.system(size: 18, weight: .bold))
      }.padding(.leading, 2).padding(.top, 49)
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet)
        TextField("搜索设置", text: $query).textFieldStyle(.plain)
        if !query.isEmpty {
          Button {
            query = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
          }.buttonStyle(.plain).help("清除搜索")
        }
      }.font(.system(size: 13)).padding(.horizontal, 11).frame(height: 32).background(
        Color.textInk.opacity(0.065), in: RoundedRectangle(cornerRadius: 10)
      ).padding(.vertical, 12)
      ScrollView {
        VStack(alignment: .leading, spacing: 4) {
          section([.home])
          section(Page.features, "功能")
          section([.energy, .general, .privacy, .about], "系统")
          if !query.isEmpty
            && !Page.allCases.contains(where: {
              ($0.rawValue + " " + $0.symbol + " " + keywords($0)).localizedCaseInsensitiveContains(
                query)
            })
          {
            Text("没有匹配的设置").foregroundStyle(Color.quiet).padding(14)
          }
        }.padding(.vertical, 1)
      }.scrollIndicators(.hidden)
      Divider().padding(.horizontal, 10).padding(.top, 9)
      HStack {
        Circle().fill(model.suspended == nil ? .green : .orange).frame(width: 7, height: 7)
        Text(model.suspended == nil ? "后台运行中" : "已暂停")
        Spacer()
        Text(version)
      }
      .font(.system(size: 12)).foregroundStyle(Color.quiet).padding(.horizontal, 14).frame(
        height: 56)
    }.padding(.horizontal, 13)
      .background(
        LinearGradient(
          colors: [Color.pilot(0xEEF1F8, 0x262A37), Color.pilot(0xE5EBF9, 0x20232F)],
          startPoint: .top, endPoint: .bottom))
  }
  @ViewBuilder var content: some View {
    switch page {
    case .home: overview
    case .keys: RuleLists(model: model, store: store)
    case .finder:
      SettingsTabs(labels: ["右键菜单", "默认打开方式"], tab: $finderTab)
      if editingDefaults {
        DefaultAppsSettings()
      } else {
        RuleLists(model: model, store: store)
      }
    case .mouse: MouseSettings(model: model, devices: model.wheel.devices, tab: model.mouseTab)
    case .display: DisplaySettings(model: model, monitors: monitors, permissions: { go(.privacy) })
    case .pin: PinSettings(model: model, pins: pins, permissions: { go(.privacy) })
    case .remote: RemoteSettings(model: model, remote: model.remote)
    case .energy: EnergySettings(model: model, feed: model.statusController)
    case .status: BarSettings(model: model, feed: model.statusController)
    case .general: general
    case .privacy: privacy
    case .about: about
    }
  }
  var overview: some View {
    VStack(alignment: .leading, spacing: 0) {
      ZStack(alignment: .leading) {
        Art("Flight").frame(height: 118)
        VStack(alignment: .leading, spacing: 12) {
          Text("DeskPilot").font(.system(size: 24, weight: .bold))
          HStack {
            Circle().fill(model.suspended == nil ? Color.green : Color.orange).frame(
              width: 8, height: 8)
            Text("\(Page.modules.filter{model.enabled($0).wrappedValue}.count) 个功能已启用").fontWeight(
              .medium)
          }
          if store.errors.isEmpty {
            Text(
              store.paused
                ? "快捷键已暂停" : store.rules.contains(where: \.enabled) ? "所有已启用的快捷键均已注册" : "暂无启用的快捷键"
            ).font(.system(size: 13))
          } else {
            Button("查看 \(store.errors.count) 条未注册的快捷键") { go(.keys) }.buttonStyle(.link)
          }
        }.padding(.horizontal, 26).foregroundStyle(Color(red: 0.12, green: 0.17, blue: 0.27))
      }.padding(.top, 12)
      HStack {
        Text("功能").font(.sectionTitle)
        Spacer()
        Button(
          model.suspended == nil ? "暂停全部" : "恢复全部",
          systemImage: model.suspended == nil ? "pause.fill" : "play.fill"
        ) { model.toggleAll() }.buttonStyle(Pill(small: true))
      }.frame(height: 64)
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 14) {
        ForEach(Page.features.filter { $0 != .remote }) { p in
          Box(inset: 18) {
            HStack(spacing: 12) {
              Button {
                go(p)
              } label: {
                HStack(spacing: 15) {
                  PageIcon(page: p, size: 40)
                  VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                      Text(p.rawValue).font(.system(size: 16, weight: .semibold))
                      Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.quiet)
                    }
                    Text(note(p)).font(.system(size: 13)).foregroundStyle(Color.quiet).lineLimit(2)
                  }
                  Spacer(minLength: 0)
                }.frame(maxHeight: .infinity).contentShape(Rectangle())
              }.buttonStyle(.plain)
              if p != .status {
                Toggle(p.rawValue, isOn: model.enabled(p)).toggleStyle(PilotSwitch(small: true))
              }
            }.frame(height: 84)
          }
        }
      }
      RemoteOverview(remote: model.remote, enabled: model.enabled(.remote)) { go(.remote) }.padding(
        .top, 14)
      if !model.smoke, let issue = Page.modules.compactMap(problem).first {
        warning(issue).padding(.top, 12)
      }
    }
  }
  var general: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("启动").font(.sectionTitle)
      Box {
        HStack(spacing: 14) {
          PageIcon(page: .general, size: 32)
          Caption(title: "登录时启动", note: "登录 Mac 后自动在菜单栏运行 DeskPilot")
          Spacer()
          if store.login == .requiresApproval {
            Button("打开登录项设置") { SMAppService.openSystemSettingsLoginItems() }.buttonStyle(Pill())
          }
          Toggle(
            "登录时启动", isOn: Binding(get: { store.login == .enabled }, set: { store.changeLogin($0) })
          ).toggleStyle(PilotSwitch())
        }.frame(height: 69)
      }
      if !store.message.isEmpty { Text(store.message).foregroundStyle(.orange) }
      Text("外观").font(.sectionTitle).padding(.top, 11)
      Box {
        HStack(spacing: 6) {
          ForEach(["跟随系统", "浅色", "深色"], id: \.self) { choice in
            let chosen = model.prefs.theme == choice
            Button {
              model.prefs.theme = choice
            } label: {
              VStack(spacing: 13) {
                Art(choice == "跟随系统" ? "Auto" : choice == "浅色" ? "Light" : "Dark")
                  .frame(width: 184, height: 107).overlay(
                    RoundedRectangle(cornerRadius: 13).stroke(
                      chosen ? Color.action : Color.clear, lineWidth: 2.3
                    ).padding(-5))
                Text(choice).foregroundStyle(chosen ? Color.action : Color.textInk).font(
                  .system(size: 13, weight: .medium))
              }.frame(maxWidth: .infinity).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : [])
          }
        }.frame(height: 171)
      }
      Text("配置备份").font(.sectionTitle).padding(.top, 11)
      BackupView(model: model, store: store)
    }.padding(.top, 20)
  }
  var privacy: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("系统权限").font(.sectionTitle)
        Spacer()
        Button("重新检查", systemImage: "arrow.clockwise") { model.refresh() }.buttonStyle(Pill())
      }
      Box(inset: 10) {
        permission(
          "辅助功能", "滚轮、侧键、媒体键、置顶时隐藏原窗和新文件重命名", "Accessibility", model.access, "accessibility", .blue,
          "隐私与安全性 › 辅助功能")
        permission(
          "蓝牙", "读取蓝牙设备电量，连接小米遥控器并接收语音", "Bluetooth", model.smoke ? true : BluetoothAccess.authorized,
          "antenna.radiowaves.left.and.right", .indigo, "隐私与安全性 › 蓝牙")
        permission(
          "输入监控", "识别小米遥控器的实体按键", "ListenEvent",
          model.smoke ? false : CGPreflightListenEventAccess(), "keyboard", .orange, "隐私与安全性 › 输入监控"
        )
        permission(
          "屏幕录制",
          pins.captureDenied && model.screenPreflight
            ? "系统拒绝捕捉窗口。若已开启，请退出并重新打开 DeskPilot，再点「重新检查」。"
            : "置顶窗口需要读取画面，无需开启「仅系统录音」", "ScreenCapture", model.screen,
          "rectangle.inset.filled.and.person.filled", .orange, "隐私与安全性 › 屏幕与系统音频录制")
        permission(
          "访达扩展", model.smoke ? "在访达右键菜单中显示自定义动作" : model.finderNote, "Finder", model.extensionOn,
          "folder.fill", .teal,
          "通用 › 登录项与扩展 › 访达")
        permission(
          "自动化", "脚本首次控制其他应用时，系统会单独询问", "Automation", nil, "gearshape.2.fill", .purple,
          "隐私与安全性 › 自动化")
      }
      if !model.smoke {
        DisclosureGroup("访达右键菜单没有出现？") {
          VStack(alignment: .leading, spacing: 10) {
            Text("先打开「访达增强」，再到「通用 › 登录项与扩展 › 访达」启用「DeskPilot 访达增强」。若找不到扩展或有多个副本，请重新注册当前版本后再检查。")
            HStack {
              Button("重新注册当前扩展") { model.refreshFinder(register: true) }.buttonStyle(
                Pill(small: true)
              ).disabled(model.finderBusy)
              Button("打开登录项与扩展") {
                model.permissionPanel.hide()
                SMAppService.openSystemSettingsLoginItems()
              }.buttonStyle(Pill(small: true))
              Button("前往访达增强") { go(.finder) }.buttonStyle(.plain).foregroundStyle(Color.action)
            }
            if !model.finderNotice.isEmpty {
              Text(model.finderNotice).foregroundStyle(Color.textInk)
            }
          }.padding(.top, 8).fixedSize(horizontal: false, vertical: true)
        }.font(.callout).foregroundStyle(Color.quiet)
      }
      if let app = PermissionApp() {
        Text("手动添加 DeskPilot").font(.sectionTitle).padding(.top, 12)
        PermissionCard(
          app: app, dismissPanel: { model.permissionPanel.hide() },
          float: { model.permissionPanel.show() }
        ).onDisappear { model.permissionPanel.hide() }
      }
      if !model.screen {
        DisclosureGroup("系统已开启录屏，但这里仍显示待开启？") {
          Text("如已更换签名，请先用「−」移除旧版，再拖入上方应用并按系统提示重新启动。").padding(.vertical, 6)
        }.font(.callout).foregroundStyle(Color.quiet)
      }
    }.padding(.top, 14)
  }
  func permission(
    _ title: String, _ note: String, _ pane: String, _ allowed: Bool?, _ symbol: String,
    _ shade: Color, _ path: String
  ) -> some View {
    HStack(spacing: 14) {
      Image(systemName: symbol).font(.system(size: 19)).foregroundStyle(shade).frame(
        width: 36, height: 36
      ).background(shade.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
      Caption(title: title, note: note)
      Spacer(minLength: 2)
      let tone: Color = allowed == true ? .green : allowed == false ? .orange : .quiet
      HStack(spacing: 7) {
        if allowed != nil { Circle().fill(tone).frame(width: 7, height: 7) }
        if pane == "ScreenCapture", pins.captureDenied, model.screenPreflight {
          Text("捕捉受限")
        } else if pane == "Finder", model.finderUnconfirmed {
          Text(model.finderBusy ? "检查中" : "未确认")
        } else if pane == "Finder", model.finderRegistration.problem != nil {
          Text("需注册")
        } else {
          Text(allowed == true ? "已开启" : allowed == false ? "待开启" : "按需授权")
        }
      }.foregroundStyle(tone).font(.system(size: 13, weight: .medium)).fixedSize()
      if pane == "Finder" && (model.finderRegistration.problem != nil || model.finderUnconfirmed) {
        Button(model.finderUnconfirmed ? "重新检查" : "重新注册", systemImage: "arrow.clockwise") {
          model.refreshFinder(register: !model.finderUnconfirmed)
        }.buttonStyle(Pill(primary: true, small: true)).disabled(model.finderBusy)
      } else {
        Button("打开设置", systemImage: "arrow.up.right") { model.settings(pane) }.buttonStyle(
          Pill(primary: allowed == false, small: true)
        ).disabled(pane == "Finder" && model.finderBusy).help(path)
      }
    }.padding(.horizontal, 12).frame(minHeight: 63).background(
      allowed == false ? Color.orange.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 12)
    ).padding(.vertical, 5).help(path)
  }
  var about: some View {
    Box(inset: 0) {
      VStack(spacing: 0) {
        Art("Flight").frame(height: 142)
        AppMark(size: 112).padding(.top, -67)
        Text("DeskPilot").font(.system(size: 28, weight: .bold)).padding(.top, 7)
        Text("版本 \(version)").foregroundStyle(Color.quiet).padding(.top, 12)
        Text("SwiftUI  ·  AppKit  ·  Finder Sync").foregroundStyle(Color.quiet).font(
          .system(size: 13)
        ).padding(.top, 12)
        Hairline().padding(.horizontal, 48).padding(.vertical, 31)
        Text("项目与致谢").font(.sectionTitle)
        ProjectLinks().padding(.top, 14)
        Button("查看来源与许可", systemImage: "doc.text") {
          if let url = Bundle.main.resourceURL?.appending(path: "Notices") {
            NSWorkspace.shared.open(url)
          }
        }.buttonStyle(Pill()).padding(.top, 32)
      }.padding(.bottom, 38)
    }.padding(.top, 14)
  }

  func keywords(_ page: Page) -> String {
    switch page {
    case .finder: return "Finder 分组 AppleScript 右键 创建文件 后缀名 扩展名 文件关联 默认打开方式 默认应用"
    case .remote: return "小米 蓝牙 语音 麦克风 无线麦 按键映射 微信输入法"
    case .keys: return "Shell AppleScript 录制"
    case .pin: return "Topit 悬浮"
    case .display: return "MonitorControl 亮度 音量"
    case .mouse: return "Mos 平滑 滚轮 滚动来缩放 Scroll to Zoom 按键映射 鼠标手势 DPI 罗技 应用配置"
    case .energy: return "用电 功率 功耗 电价 电费 统计 峰谷 能耗"
    case .status: return "功率 电费 监控 菜单栏 蓝牙 电量 耳机 鼠标 网速 上传 下载 CPU GPU 温度 内存 系统盘 硬盘 剩余空间"
    case .general: return "登录 主题 导出 备份 恢复"
    default: return "DeskPilot"
    }
  }
  func note(_ page: Page) -> String {
    switch page {
    case .keys:
      return "\(store.rules.count) 条快捷键"
        + (store.errors.isEmpty ? "" : " · \(store.errors.count) 条未注册")
    case .finder:
      return
        "\(model.tree.children(nil).count) 个一级项 · \(model.tree.entries.filter(\.group).count) 个分组"
    case .mouse:
      return "\(model.mouseConfig.apps("").count) 个应用 · " + (model.prefs.zoom ? "缩放已开启" : "缩放已关闭")
    case .status:
      return "\(model.barPrefs.enabled.count + model.barPrefs.visibleDevices.count) 项指标已开启"
    case .pin: return "\(pins.pinned.count) 个窗口已置顶"
    default: return "\(monitors.list.count) 台显示器"
    }
  }
  func problem(_ p: Page) -> String? {
    guard model.enabled(p).wrappedValue else { return nil }
    switch p {
    case .remote
    where !model.access || !CGPreflightListenEventAccess() || BluetoothAccess.authorized == false:
      return "遥控器需要蓝牙、输入监控和辅助功能权限"
    case .finder: return model.finderProblem
    case .pin where !model.screen: return pins.captureDenied ? "屏幕捕捉受限，请检查权限" : "窗口置顶需要录屏权限"
    case .pin where !model.access: return "隐藏原窗口需要辅助功能权限，当前仅支持在原位置同步置顶"
    case .mouse:
      return !model.access
        ? "请在辅助功能中允许 DeskPilot" : !model.wheel.active ? "鼠标监听启动失败，请检查权限并重新启用" : nil
    default: return nil
    }
  }
  func warning(_ text: String) -> some View {
    HStack {
      Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
      Text(text)
      Spacer()
      Button("查看权限") { go(.privacy) }
    }.padding(15).background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
  }
}
