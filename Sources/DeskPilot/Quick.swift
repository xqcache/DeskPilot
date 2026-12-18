import ScreenCaptureKit
import SwiftUI

private struct QuickCard<Content: View>: View {
  @ViewBuilder let content: () -> Content
  var body: some View {
    VStack(alignment: .leading, spacing: 0) { content() }
      .padding(.horizontal, 14).padding(.vertical, 10)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        Color.paper,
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

struct Quick: View {
  @ObservedObject var model: Model
  @ObservedObject var pins: Pins
  @ObservedObject var monitors: Monitors
  var dismissQuick: () -> Void = {}
  @State private var displayID: UInt32?
  private var app: TargetApp? { model.target }
  private var display: Monitors.Display? {
    monitors.list.first { $0.id == displayID } ?? monitors.list.first
  }
  private var windows: [SCWindow] {
    PinRows(model: model, pins: pins, filtered: true).rows
  }
  private var hasWarning: Bool {
    (model.remotePrefs.enabled && !model.smoke
      && (!model.access || !CGPreflightListenEventAccess() || RemoteControl.bluetooth == false))
      || (model.prefs.pin && (!model.screen || !model.access))
      || (model.tree.enabled && model.finderProblem != nil)
      || ((model.prefs.mouse || model.prefs.zoom || (model.prefs.display && model.prefs.media))
        && !model.access)
  }

  var body: some View {
    VStack(spacing: 12) {
      header
      QuickCard {
        targetMenu
        Divider().padding(.vertical, 6)
        scrollRow
        zoomRow
        pinRow
        if model.prefs.pin && model.screen && !pins.issue.isEmpty {
          Text(pins.issue).font(.caption).foregroundStyle(.orange).fixedSize(
            horizontal: false, vertical: true)
        }
      }
      if model.prefs.display, let display { monitor(display) }
      if model.remotePrefs.enabled {
        QuickCard { RemoteQuick(model: model, remote: model.remote) }
      }
      HStack {
        Text("全局开关").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        Spacer()
        Button {
          model.toggleAll()
        } label: {
          Label(
            model.suspended == nil ? "暂停全部" : "恢复全部",
            systemImage: model.suspended == nil ? "pause.fill" : "play.fill"
          )
          .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.accentColor)
          .padding(.horizontal, 5).padding(.vertical, 3)
        }.buttonStyle(QuietButton())
      }.padding(.leading, 5)
      QuickCard {
        Grid(horizontalSpacing: 19, verticalSpacing: 6) {
          GridRow {
            module(.keys)
            module(.finder)
          }
          GridRow {
            module(.mouse)
            module(.zoom)
          }
          GridRow {
            module(.display)
            module(.pin)
          }
          GridRow {
            module(.remote)
            Color.clear.frame(height: 1)
          }
        }
      }
      HStack {
        Button {
          model.show(.privacy)
        } label: {
          HStack(spacing: 5) {
            PageIcon(page: .privacy, size: 22)
            Text("权限管理")
            if hasWarning { Circle().fill(.orange).frame(width: 6, height: 6) }
          }.padding(.vertical, 5).padding(.horizontal, 6)
        }
        Spacer()
        Button {
          NSApp.terminate(nil)
        } label: {
          Text("退出 DeskPilot").padding(.vertical, 5).padding(.horizontal, 6)
        }.help("退出 DeskPilot")
      }.buttonStyle(QuietButton()).font(.system(size: 12, weight: .medium)).foregroundStyle(
        .secondary)
    }
    .font(.system(size: 13)).toggleStyle(PilotSwitch(small: true)).foregroundStyle(Color.textInk)
    .tint(Color.action)
    .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 12)
    .frame(width: 394).fixedSize(horizontal: false, vertical: true)
    .background(Color.canvas)
  }

  private var header: some View {
    HStack(spacing: 8) {
      AppMark(size: 34)
      Text("DeskPilot").font(.system(size: 17, weight: .bold, design: .rounded))
      Spacer()
      Button {
        model.show(.home)
      } label: {
        Image(systemName: "gearshape").font(.system(size: 16, weight: .medium))
          .frame(width: 30, height: 30)
      }.buttonStyle(QuietButton()).focusEffectDisabled().foregroundStyle(.secondary)
        .help("打开设置").accessibilityLabel("打开设置")
    }.padding(.horizontal, 4).padding(.bottom, 1)
  }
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
            Label("跟随当前活动应用", systemImage: "checkmark")
          } else {
            Text("跟随当前活动应用")
          }
        }
        if let front = model.front { Button("固定选择 · " + front.name) { model.selected = front } }
        Divider()
        Menu("运行中的应用程序") {
          ForEach(model.apps, id: \.pid) { a in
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
        Button("从访达中选择…") { model.choose { model.selected = $0 } }
      } label: {
        HStack(spacing: 6) {
          Text(app?.name ?? "选择应用").font(.system(size: 14, weight: .semibold)).lineLimit(1)
            .truncationMode(.middle).frame(maxWidth: 155, alignment: .leading)
          Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
        }
      }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .frame(maxWidth: 179, alignment: .leading).clipped().help(app?.name ?? "选择应用")
      Spacer(minLength: 0)
      if model.selected == nil {
        Text("跟随前台").font(.system(size: 12)).foregroundStyle(Color.quiet)
      } else {
        Button("跟随前台") { model.selected = nil }.font(.callout).buttonStyle(.link)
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
  private var scrollRow: some View {
    row(.mouse, "平滑滚动") {
      if let app, model.prefs.mouse && model.prefs.smooth {
        Toggle(
          "平滑滚动",
          isOn: Binding(
            get: { !model.prefs.exceptions.contains(app.id) },
            set: {
              if $0 {
                model.prefs.exceptions.remove(app.id)
              } else {
                model.prefs.exceptions.insert(app.id)
              }
            })
        ).labelsHidden().controlSize(.small)
      } else {
        Button("前往设置") { model.show(.mouse) }.buttonStyle(.link).font(.callout)
      }
    }
  }
  private var zoomRow: some View {
    row(.zoom, "滚动来缩放") {
      if let app, model.prefs.zoom {
        Menu {
          ForEach(ZoomMode.allCases, id: \.self) { mode in
            Button {
              model.prefs.modes[app.id] = mode
            } label: {
              if model.prefs.mode(app.id) == mode {
                Label(mode.rawValue, systemImage: "checkmark")
              } else {
                Text(mode.rawValue)
              }
            }
          }
          Divider()
          Button("使用全局设置") { model.prefs.modes[app.id] = nil }
        } label: {
          menuText(model.prefs.mode(app.id).rawValue)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
      } else {
        Button("前往设置") { model.show(.zoom) }.buttonStyle(.link).font(.callout)
      }
    }
  }
  private func menuText(_ value: String) -> some View {
    HStack(spacing: 5) {
      Text(value).lineLimit(1)
      Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
    }.font(.system(size: 13, weight: .medium)).foregroundStyle(Color.action)
  }
  private var pinRow: some View {
    row(.pin, "窗口置顶") {
      if !model.prefs.pin {
        Button("前往设置") { model.show(.pin) }.buttonStyle(.link).font(.callout)
      } else if !model.screen {
        Button {
          model.show(.privacy)
        } label: {
          Label(pins.captureDenied ? "检查录屏权限" : "允许录屏", systemImage: "lock").font(
            .system(size: 12, weight: .medium)
          )
          .foregroundStyle(.orange)
        }.buttonStyle(.plain)
      } else {
        Button {
          dismissQuick()
          DispatchQueue.main.async { model.pickWindow() }
        } label: {
          Label("点选窗口", systemImage: "scope")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.accentColor).padding(.horizontal, 8).padding(.vertical, 5)
            .background(Color.accentColor.opacity(0.1), in: Capsule())
        }.buttonStyle(.plain).fixedSize().help("点击屏幕上的窗口以置顶或取消置顶，按 Esc 取消选择")
        Menu {
          if windows.isEmpty { Text("当前应用没有可置顶的窗口") }
          ForEach(windows, id: \.windowID) { w in
            let title =
              w.title?.trimmed.isEmpty == false
              ? w.title! : (app?.name ?? "窗口") + " · \(w.windowID)"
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
          Button("刷新窗口") { pins.refresh() }
          if !pins.pinned.isEmpty {
            Button("取消全部置顶") {
              pins.stop(reveal: true)
              pins.refresh()
            }
          }
        } label: {
          menuText("窗口列表")
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
      }
    }
  }
  private func monitor(_ d: Monitors.Display) -> some View {
    QuickCard {
      HStack(spacing: 7) {
        PageIcon(page: .display, size: 24)
        Text(d.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
        Spacer()
        if monitors.probing { ProgressView().controlSize(.mini) }
        Text(d.software ? "软件调光" : "DDC/CI").font(.system(size: 11)).foregroundStyle(.secondary)
        Menu {
          if monitors.list.count > 1 {
            ForEach(monitors.list) { item in Button(item.name) { displayID = item.id } }
            Divider()
          }
          if d.maxBright > 0 {
            Button(d.software ? "使用 DDC/CI" : "使用软件调光") { monitors.useSoftware(d.id, !d.software) }
          }
          Button("检测 DDC/CI") { monitors.scan(hardware: true) }.disabled(monitors.probing)
          Button("恢复软件亮度") {
            for item in monitors.list where item.software { monitors.set(item.id, 100) }
          }.disabled(monitors.probing)
          Divider()
          Button("显示器设置…") { model.show(.display) }
        } label: {
          Image(systemName: "ellipsis").font(.system(size: 16)).foregroundStyle(.secondary)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(
          "切换显示器和调光方式")
      }.frame(height: 30)
      level(d, false)
      if d.maxVolume > 0 && model.prefs.panelVolume { level(d, true) }
      if !monitors.message.isEmpty {
        Text(monitors.message).font(.caption).foregroundStyle(.secondary)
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
        }.buttonStyle(.plain).help("切换静音")
      } else {
        Image(systemName: "sun.max.fill").foregroundStyle(.orange).frame(width: 20)
      }
      Slider(
        value: Binding(get: { value }, set: { monitors.set(d.id, $0, volume: sound) }),
        in: (d.software && !sound ? 15.0 : 0.0)...100
      )
      .accessibilityLabel(sound ? "音量" : "亮度")
      Text("\(Int(value.rounded()))%").monospacedDigit().foregroundStyle(.secondary).frame(
        width: 42, alignment: .trailing)
    }.frame(height: 36).disabled(monitors.probing)
  }
  private func module(_ p: Page) -> some View {
    HStack(spacing: 3) {
      Button {
        model.show(p)
      } label: {
        HStack(spacing: 6) {
          PageIcon(page: p, size: 23)
          Text(p.rawValue).font(.system(size: 13, weight: .medium)).lineLimit(1)
          Spacer(minLength: 0)
        }.frame(height: 35).contentShape(Rectangle())
      }.buttonStyle(QuietButton()).help("打开" + p.rawValue + "设置")
      Toggle(p.rawValue, isOn: model.enabled(p)).labelsHidden().controlSize(.small)
    }
  }
}
