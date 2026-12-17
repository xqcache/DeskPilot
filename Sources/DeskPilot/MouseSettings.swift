import SwiftUI

struct MouseSettings: View {
  @ObservedObject var model: Model
  let zoom: Bool
  @State var tab = 0
  var labels: [String] { zoom ? ["触发与手感", "各应用选项", "高级"] : ["滚动", "应用例外", "按键映射"] }
  var body: some View {
    VStack(alignment: .leading, spacing: 25) {
      SettingsTabs(labels: labels, tab: $tab)
      if tab == 0 {
        HStack(alignment: .top, spacing: 20) {
          if zoom { zoomOptions } else { scrollOptions }
          WheelPreview(zoom: zoom, prefs: model.prefs).frame(width: 288)
        }
      } else if tab == 1 {
        exceptions
      } else if zoom {
        advanced
      } else {
        mapping
      }
    }
  }
  var scrollOptions: some View {
    VStack(alignment: .leading, spacing: 13) {
      Text("滚动方式").font(.sectionTitle)
      Box {
        Setting("平滑滚动") { Toggle("平滑滚动", isOn: $model.prefs.smooth).toggleStyle(PilotSwitch()) }
        Hairline()
        Setting("平滑方向") {
          HStack(spacing: 24) {
            Toggle("垂直", isOn: $model.prefs.vertical)
            Toggle("水平", isOn: $model.prefs.horizontal)
          }.toggleStyle(.checkbox).disabled(!model.prefs.smooth)
        }
        Hairline()
        Setting("反向滚动") { Toggle("反向滚动", isOn: $model.prefs.reverse).toggleStyle(PilotSwitch()) }
      }
      Text("滚动手感").font(.sectionTitle).padding(.top, 12)
      Box {
        Meter(
          name: "每格距离", value: $model.prefs.speed, range: 8...180,
          display: "\(Int(model.prefs.speed)) 像素")
        Hairline()
        Meter(
          name: "滚动速度", value: $model.prefs.rate, range: 0.5...5,
          display: String(format: "%.1f×", model.prefs.rate))
        Hairline()
        Meter(
          name: "滚动阈值", value: $model.prefs.dead, range: 0...10,
          display: "\(Int(model.prefs.dead)) 像素"
        ).help("忽略小于该距离的滚动")
        Hairline()
        Meter(
          name: "平滑时长", value: $model.prefs.duration, range: 40...650,
          display: "\(Int(model.prefs.duration)) 毫秒")
      }
      Label("仅调整鼠标滚轮，触控板保留系统手感。", systemImage: "info.circle").font(.system(size: 12.5))
        .foregroundStyle(Color.quiet)
    }
  }
  var zoomOptions: some View {
    VStack(alignment: .leading, spacing: 13) {
      Text("触发方式").font(.sectionTitle)
      Box {
        Setting("触发按键", 62) {
          Choice("触发按键", $model.prefs.trigger, Trigger.allCases, width: 176) { $0.rawValue }
        }
        Hairline()
        Setting("默认方式", 62) {
          Choice("默认方式", $model.prefs.zoomMode, ZoomMode.allCases) { $0.rawValue }
        }
        Hairline()
        Setting("反转缩放方向", 62) {
          Toggle("反转缩放方向", isOn: $model.prefs.invertZoom).toggleStyle(PilotSwitch())
        }
      }
      Text("缩放手感").font(.sectionTitle).padding(.top, 13)
      Box {
        Meter(
          name: "缩放速度", value: $model.prefs.power, range: 0.25...3,
          display: String(format: "%.2f×", model.prefs.power)
        ).frame(height: 76)
      }
      HStack(spacing: 13) {
        Text(model.prefs.trigger.rawValue).fontWeight(.medium).padding(.horizontal, 12).frame(
          height: 28
        ).background(Color.paper, in: RoundedRectangle(cornerRadius: 7)).overlay(
          RoundedRectangle(cornerRadius: 7).stroke(Color.strokeLine))
        Image(systemName: "plus")
        Image(systemName: "computermouse").font(.title2)
        Image(systemName: "arrow.up.arrow.down")
      }.padding(.vertical, 14)
      Group {
        Text("按住 \(model.prefs.trigger.rawValue) 并滚动鼠标滚轮，即可放大或缩小。")
        Text("不支持捏合的应用，可单独改用 ⌘ + / −。")
      }.font(.system(size: 13)).foregroundStyle(Color.quiet)
    }
  }
  var exceptions: some View {
    let ids = zoom ? Array(model.prefs.modes.keys).sorted() : model.prefs.exceptions.sorted()
    return VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(zoom ? "为应用单独设置缩放方式" : "使用系统滚动的应用").font(.sectionTitle)
        Spacer()
        AppPicker(model: model, title: "添加应用") { app in
          if zoom {
            if model.prefs.modes[app.id] == nil { model.prefs.modes[app.id] = model.prefs.zoomMode }
          } else {
            model.prefs.exceptions.insert(app.id)
          }
        }
      }
      Box {
        if ids.isEmpty {
          Label(zoom ? "所有应用都使用默认缩放方式" : "尚未添加例外应用", systemImage: "square.stack").foregroundStyle(
            Color.quiet
          ).frame(maxWidth: .infinity, minHeight: 115)
        }
        ForEach(ids, id: \.self) { id in
          if id != ids.first { Hairline() }
          HStack(spacing: 18) {
            AppGlyph(id: id)
            Text(TargetApp(id).name).fontWeight(.medium).lineLimit(1).help(id)
            Spacer()
            if zoom {
              Choice(
                "此应用的缩放方式",
                Binding(get: { model.prefs.mode(id) }, set: { model.prefs.modes[id] = $0 }),
                ZoomMode.allCases
              ) { $0.rawValue }
            } else {
              Text("系统滚动").font(.callout).foregroundStyle(Color.quiet)
            }
            Button {
              if zoom { model.prefs.modes[id] = nil } else { model.prefs.exceptions.remove(id) }
            } label: {
              Image(systemName: "minus.circle").font(.system(size: 17))
            }.buttonStyle(.plain).foregroundStyle(Color.quiet).help("移除 " + TargetApp(id).name)
          }.frame(height: 76)
        }
      }
      Label(zoom ? "移除应用后，缩放方式会恢复为全局设置。" : "这些应用不使用平滑滚动，移除后恢复全局设置。", systemImage: "info.circle")
        .font(.system(size: 13)).foregroundStyle(Color.quiet)
    }.padding(.top, 5)
  }
  var advanced: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("触控板与连续滚动设备").font(.sectionTitle)
      Box {
        HStack(spacing: 18) {
          Image(systemName: "rectangle.and.hand.point.up.left").font(.title).foregroundStyle(
            Color.action
          ).frame(width: 36)
          Caption(title: "接管连续滚动设备", note: "在触控板上也可使用设置的触发键缩放。")
          Spacer()
          Toggle("接管连续滚动设备", isOn: $model.prefs.continuous)
        }.frame(height: 82)
        Hairline()
        HStack(spacing: 18) {
          Image(systemName: "wind").font(.title).foregroundStyle(.teal).frame(width: 36)
          Caption(title: "允许惯性缩放", note: "手指离开触控板后，缩放逐渐停止。")
          Spacer()
          Toggle("允许惯性缩放", isOn: $model.prefs.inertia).disabled(!model.prefs.continuous)
        }.frame(height: 82)
      }.toggleStyle(PilotSwitch())
      Label("如果希望保留触控板的原生手势，可关闭接管。", systemImage: "info.circle").font(.system(size: 13))
        .foregroundStyle(Color.quiet)
    }.padding(.top, 9)
  }
  var mapping: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("鼠标侧键").font(.sectionTitle)
      Box {
        HStack(spacing: 30) {
          ZStack {
            RoundedRectangle(cornerRadius: 14).fill(Color.soft)
            Capsule().fill(Color.paper).frame(width: 80, height: 118).shadow(
              color: .black.opacity(0.12), radius: 5, y: 2)
            Capsule().fill(Color.quiet.opacity(0.3)).frame(width: 9, height: 25).offset(y: -28)
            ForEach([3, 4], id: \.self) { key in
              HStack(spacing: 0) {
                Text("\(key)").font(.caption.bold()).frame(width: 20, height: 20).foregroundStyle(
                  .white
                ).background(Color.action, in: Circle())
                Color.action.frame(width: 15, height: 1)
                Capsule().fill(Color.action).frame(width: 6, height: 23)
              }.offset(x: -57, y: key == 3 ? 16 : -13)
            }
          }.frame(width: 195, height: 152)
          VStack(spacing: 0) {
            Setting("映射鼠标侧键", 63) {
              Toggle("映射鼠标侧键", isOn: $model.prefs.side).toggleStyle(PilotSwitch())
            }
            Hairline()
            Setting("侧键 3", 63) {
              Choice("侧键 3", $model.prefs.back, SideAction.allCases) { $0.rawValue }.disabled(
                !model.prefs.side)
            }
            Hairline()
            Setting("侧键 4", 63) {
              Choice("侧键 4", $model.prefs.forward, SideAction.allCases) { $0.rawValue }.disabled(
                !model.prefs.side)
            }
          }
        }
      }
      Text("按住修饰键滚动").font(.sectionTitle).padding(.top, 12)
      Box {
        modifier("加速滚动", $model.prefs.accelerate)
        Hairline()
        modifier("切换滚动轴", $model.prefs.swap)
        Hairline()
        modifier("临时禁用", $model.prefs.bypass)
      }
      Text("后退与前进使用 ⌘[ 和 ⌘]。侧键同时用于缩放时，优先触发缩放。").font(.callout).foregroundStyle(Color.quiet)
    }.padding(.top, 4)
  }
  func modifier(_ name: String, _ binding: Binding<Trigger?>) -> some View {
    Setting(name, 56) {
      Choice(name, binding, [nil] + Trigger.allCases.prefix(5).map(Optional.some), width: 182) {
        $0?.rawValue ?? "无"
      }
    }
  }
}
