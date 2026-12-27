import ScreenCaptureKit
import SwiftUI

struct AppPicker: View {
  @ObservedObject var model: Model
  let title: String
  var runningApps: [TargetApp]? = nil
  var all: (() -> Void)? = nil
  var pick: (TargetApp) -> Void
  var body: some View {
    Menu {
      if let all {
        Button(L("全部应用"), action: all)
        Divider()
      }
      if let f = model.front { Button(L("当前应用 · ") + f.name) { pick(f) } }
      Menu(L("运行中的应用程序")) {
        ForEach(runningApps ?? model.apps, id: \.pid) { app in
          Button(app.name + "  ·  \(app.pid ?? 0)") { pick(app) }
        }
      }
      Button(L("从访达中选择…")) { model.choose(pick) }
    } label: {
      if all != nil {
        HStack {
          Text(title).lineLimit(1).truncationMode(.middle)
          Spacer()
          Image(systemName: "chevron.up.chevron.down").font(.caption)
        }
        .padding(.horizontal, 12).frame(width: 150, height: 32).background(
          Color.soft, in: RoundedRectangle(cornerRadius: 9))
      } else {
        Label(title, systemImage: "plus").font(.system(size: 13, weight: .medium)).foregroundStyle(
          .white
        ).padding(.horizontal, 15).frame(height: 32).background(Color.action, in: Capsule())
      }
    }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(title)
  }
}
struct DisplaySettings: View {
  @ObservedObject var model: Model
  @ObservedObject var monitors: Monitors
  let permissions: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(L("已连接的显示器")).font(.sectionTitle)
        Spacer()
        if monitors.probing {
          ProgressView().controlSize(.small)
          Text(L("正在检测…")).foregroundStyle(Color.quiet)
        }
        Button(L("检测 DDC/CI"), systemImage: "arrow.clockwise") { monitors.scan(hardware: true) }
          .buttonStyle(Pill())
          .disabled(!model.prefs.display || monitors.probing).help(L("在外接显示器上启用 DDC/CI 后检测硬件亮度和音量"))
      }
      if monitors.list.isEmpty {
        Box {
          Label(model.prefs.display ? L("暂未检测到显示器") : L("启用后可调整亮度和音量"), systemImage: "display")
            .foregroundStyle(Color.quiet).frame(height: 105)
        }
      }
      ForEach(monitors.list) { d in
        display(d).disabled(monitors.probing || !model.prefs.display)
      }
      if !monitors.message.isEmpty {
        Text(monitors.message).font(.callout).foregroundStyle(Color.quiet)
      }
      Text(L("控制方式")).font(.sectionTitle).padding(.top, 7)
      Box {
        Setting(L("用键盘控制主屏幕亮度、音量和静音")) { Toggle(L("媒体键"), isOn: $model.prefs.media) }
        Hairline()
        Setting(L("在快捷面板显示音量")) { Toggle(L("显示音量"), isOn: $model.prefs.panelVolume) }
      }.toggleStyle(PilotSwitch())
      if model.prefs.media && !model.access {
        Button(L("媒体键需要辅助功能权限，前往设置"), action: permissions).buttonStyle(InlineAction())
      }
    }.padding(.top, 16)
  }
  func display(_ d: Monitors.Display) -> some View {
    Box(inset: 24) {
      HStack(spacing: 29) {
        VStack(spacing: 0) {
          Art(monitors.list.first?.id == d.id ? "Day" : "Night").frame(width: 121, height: 74)
            .padding(4).background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 9))
          Rectangle().fill(Color.gray.opacity(0.45)).frame(width: 20, height: 11)
          Capsule().fill(Color.gray.opacity(0.55)).frame(width: 57, height: 4)
        }.padding(.horizontal, 5)
        VStack(spacing: 12) {
          HStack {
            Text(d.name).font(.system(size: 16, weight: .semibold)).lineLimit(1).truncationMode(
              .middle
            ).help(d.name)
            Spacer()
            if d.maxBright > 0 {
              Choice(
                L("调光方式"), Binding(get: { d.software }, set: { monitors.useSoftware(d.id, $0) }),
                [false, true], width: 126
              ) { $0 ? L("软件调光") : "DDC/CI" }
            } else {
              Text(L("软件调光")).foregroundStyle(Color.quiet).font(.system(size: 13))
            }
          }.frame(height: 32)
          level(d, false)
          if d.maxVolume > 0 { level(d, true) }
          if d.software {
            HStack {
              Text(L("软件调光仅调整画面亮度")).foregroundStyle(Color.quiet)
              Spacer()
              Button(L("恢复软件亮度")) { monitors.set(d.id, 100) }.buttonStyle(InlineAction())
            }.font(.system(size: 13)).frame(height: 28)
          }
        }
      }.padding(.vertical, 19).frame(minHeight: 165)
    }
  }
  func level(_ d: Monitors.Display, _ sound: Bool) -> some View {
    let value = sound ? d.volume : d.software ? d.dim : d.brightness
    let label = sound ? L("音量") : L("亮度")
    return HStack(spacing: 14) {
      Label(label, systemImage: sound ? "speaker.wave.2" : "sun.max").frame(
        width: 75, alignment: .leading)
      Slider(
        value: Binding(get: { value }, set: { monitors.set(d.id, $0, volume: sound) }),
        in: (d.software && !sound ? 15.0 : 0)...100
      ).accessibilityLabel(label)
      Text("\(Int(value.rounded()))%").monospacedDigit().frame(width: 50, alignment: .trailing)
      if sound {
        Button(value == 0 ? L("取消静音") : L("静音")) { _ = monitors.adjust(7, display: d.id) }.buttonStyle(
          Pill(small: true))
      }
    }.frame(height: 33)
  }
}
struct PinSettings: View {
  @ObservedObject var model: Model
  @ObservedObject var pins: Pins
  let permissions: () -> Void
  @State private var filtered = false
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(L("置顶镜像")).font(.sectionTitle)
      Box {
        HStack(spacing: 26) {
          Art("Day").frame(width: 180, height: 114).overlay {
            VStack(spacing: 4) {
              HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { _ in
                  Circle().fill(Color.gray.opacity(0.5)).frame(width: 4, height: 4)
                }
                Spacer()
              }
              Image(systemName: "pin.fill").font(.title2).foregroundStyle(Color.action).frame(
                width: 92, height: 46
              ).background(Color.action.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
            }.padding(8).frame(width: 108).background(
              Color.paper, in: RoundedRectangle(cornerRadius: 8)
            ).shadow(radius: 6, y: 3).opacity(model.prefs.opacity).offset(x: 16, y: 1)
          }
          VStack(spacing: 0) {
            HStack {
              Caption(title: L("鼠标穿透"), note: L("关闭时操作原窗口，开启时点击下方窗口"))
              Spacer()
              Toggle(L("鼠标穿透"), isOn: $model.prefs.clickThrough).toggleStyle(PilotSwitch())
            }.frame(height: 74)
            Hairline()
            Meter(
              name: L("不透明度"), value: $model.prefs.opacity, range: 0.2...1,
              display: "\(Int((model.prefs.opacity*100).rounded()))%", labelWidth: 87
            ).frame(height: 72)
          }
        }.frame(minHeight: 150)
      }
      HStack(spacing: 14) {
        Text(L("选择窗口")).font(.sectionTitle)
        Spacer()
        Button(L("点选窗口"), systemImage: "scope") {
          if model.screen { model.pickWindow() } else { permissions() }
        }.buttonStyle(Pill(primary: true))
        AppPicker(
          model: model, title: filtered ? model.target?.name ?? L("选择应用") : L("全部应用"),
          all: {
            filtered = false
            pins.refresh()
          }
        ) {
          model.selected = $0
          filtered = true
          pins.refresh()
        }
        Button {
          pins.refresh()
        } label: {
          Image(systemName: "arrow.clockwise").frame(width: 26, height: 26)
        }.buttonStyle(.plain).foregroundStyle(Color.action).help(L("刷新窗口"))
      }.padding(.top, 8).disabled(!model.prefs.pin)
      if model.prefs.pin {
        PinRows(model: model, pins: pins, filtered: filtered)
      } else {
        Box { Label(L("请先启用窗口置顶"), systemImage: "pin").foregroundStyle(Color.quiet).frame(height: 88) }
      }
      HStack {
        Text(L("拖动边框调整大小。红叉关闭原窗口，大头针取消置顶。")).foregroundStyle(Color.quiet)
        Spacer()
        if !pins.pinned.isEmpty {
          Button(L("取消全部置顶（\(pins.pinned.count)）")) {
            pins.stop(reveal: true)
            pins.refresh()
          }.buttonStyle(InlineAction())
        }
      }.font(.system(size: 13))
    }.padding(.top, 20)
  }
}
struct PinRows: View {
  @ObservedObject var model: Model
  @ObservedObject var pins: Pins
  var filtered: Bool
  var rows: [SCWindow] {
    filtered ? Self.windows(pins.windows, matching: model.target) : pins.windows
  }
  static func windows(_ windows: [SCWindow], matching app: TargetApp?) -> [SCWindow] {
    guard let app else { return [] }
    return windows.filter { w in
      if let pid = app.pid { return w.owningApplication?.processID == pid }
      return w.owningApplication?.bundleIdentifier == app.id
    }
  }
  var body: some View {
    let windows = rows
    return Box {
      if !pins.issue.isEmpty { Text(pins.issue).foregroundStyle(.orange).padding(.vertical, 12) }
      if windows.isEmpty && pins.issue.isEmpty {
        Text(L("没有可置顶的窗口")).foregroundStyle(Color.quiet).frame(height: 78)
      }
      ForEach(windows, id: \.windowID) { w in
        if windows.first?.windowID != w.windowID { Hairline() }
        windowRow(w)
      }
    }
  }
  func windowRow(_ w: SCWindow) -> some View {
    let pinned = pins.pinned[w.windowID] != nil
    let app = w.owningApplication?.applicationName ?? L("窗口")
    let title = w.title?.trimmed.isEmpty == false ? w.title! : app + " · \(w.windowID)"
    return HStack(spacing: 14) {
      AppGlyph(id: w.owningApplication?.bundleIdentifier ?? "", size: 37)
      Text(title).lineLimit(1).truncationMode(.middle).help(title)
      Spacer(minLength: 0)
      Text(app).foregroundStyle(Color.quiet).lineLimit(1).font(.system(size: 13)).frame(
        width: 154, alignment: .leading)
      Image(systemName: "pin.fill").foregroundStyle(Color.action).opacity(pinned ? 1 : 0)
      Button(pinned ? L("取消置顶") : L("置顶")) { pins.toggle(w, model.prefs) }.buttonStyle(Pill(small: true))
        .frame(width: 90, alignment: .trailing)
    }.frame(height: 57)
  }
}
