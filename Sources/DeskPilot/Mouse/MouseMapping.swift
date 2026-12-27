import SwiftUI

struct MouseArtwork: View {
  let master: Bool, side: Bool
  private static let icons = [false, true].map { side -> NSImage? in
    let file = "MX-Master-3S-" + (side ? "side" : "top")
    guard
      let url = Bundle.main.url(forResource: file, withExtension: "svg", subdirectory: "Artwork")
    else { return nil }
    return NSImage(contentsOf: url)
  }
  var body: some View {
    if master, let icon = Self.icons[side ? 1 : 0] {
      Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().shadow(
        color: .black.opacity(0.22), radius: 7, y: 5)
    } else {
      Image(systemName: "computermouse.fill").resizable().scaledToFit().foregroundStyle(.secondary)
        .padding(20)
    }
  }
}
struct MouseDiagram: View {
  let master: Bool, side: Bool
  var selected: Int?
  var keys: [Int]
  var choose: (Int) -> Void
  var points: [Int: CGPoint] {
    if side {
      return [
        3: .init(x: 0.2075, y: 0.61), 4: .init(x: 0.352, y: 0.61),
        MouseKey.thumb: .init(x: 0.42, y: 0.88), MouseKey.left: .init(x: 0.21, y: 0.38),
        MouseKey.right: .init(x: 0.36, y: 0.38),
      ]
    }
    return [
      0: .init(x: 0.36, y: 0.2), 1: .init(x: 0.77, y: 0.2), 2: .init(x: 0.57, y: 0.23),
      MouseKey.mode: .init(x: 0.57, y: 0.42), MouseKey.up: .init(x: 0.57, y: 0.11),
      MouseKey.down: .init(x: 0.57, y: 0.34),
    ]
  }
  var body: some View {
    GeometryReader { geo in
      let ratio: CGFloat = side ? 400 / 188 : 240 / 340
      let w = min(geo.size.width, geo.size.height * ratio)
      let h = w / ratio
      ZStack {
        MouseArtwork(master: master, side: side).frame(width: w, height: h)
        if master {
          ForEach(keys, id: \.self) { key in
            if let point = points[key] {
              Button {
                choose(key)
              } label: {
                Circle().fill(selected == key ? Color.action : Color.gray).frame(
                  width: 14, height: 14
                )
                .overlay(Circle().stroke(.white, lineWidth: 2))
                .background(
                  Circle().fill(Color.action.opacity(0.33)).frame(width: 31, height: 31).opacity(
                    key == selected ? 1 : 0)
                )
                .frame(width: 27, height: 27).contentShape(Circle())
              }.buttonStyle(.plain).help(MouseKey.name(key)).accessibilityLabel(MouseKey.name(key))
                .position(x: point.x * w, y: point.y * h)
            }
          }
        }
      }.frame(width: w, height: h).position(x: geo.size.width / 2, y: geo.size.height / 2)
    }
  }
}
struct MouseEdit: Identifiable {
  let id = UUID()
  var scope: MouseScope
  var key: Int
  var index: Int
  var direction: Int? = nil
}
extension MouseSettings {
  var mappingView: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        scopes
        Spacer()
        Toggle(L("映射"), isOn: binding(\.mapping)).toggleStyle(.checkbox)
        if isMaster {
          Picker(L("布局"), selection: $layout) {
            Text(L("俯视")).tag(0)
            Text(L("侧视")).tag(1)
            Text(L("列表")).tag(2)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 182)
        }
      }
      HStack(alignment: .top, spacing: 16) {
        if layout == 2 || !isMaster {
          buttonList
        } else {
          VStack(spacing: 16) {
            Text(device?.name ?? "MX Master 3S").font(.sectionTitle)
            MouseDiagram(master: true, side: layout == 1, selected: selected, keys: controls) {
              selected = $0
            }.frame(height: 303)
            Text(L("点击标记选择按键")).foregroundStyle(Color.quiet)
          }.padding(18).frame(maxWidth: .infinity, minHeight: 444).background(
            Color.soft, in: RoundedRectangle(cornerRadius: 16))
        }
        VStack(spacing: 14) {
          mappingDetail
          Box {
            Setting(L("按键测试")) {
              Toggle(L("按键测试"), isOn: $devices.testing).disabled(
                !model.prefs.mouse || !model.wheel.active)
            }
            Text(L("测试时只显示按键反馈，不执行映射或计入统计。")).font(.caption).foregroundStyle(Color.quiet)
            HStack {
              if devices.testing, let k = devices.last {
                Text(L("刚刚按下 · ") + MouseKey.name(k)).foregroundStyle(Color.textInk)
              }
              Spacer()
              Button(L("学习与检测 ›")) {
                tab = 0
                DispatchQueue.main.async { startTest() }
              }.foregroundStyle(Color.textInk)
            }.frame(height: 45)
          }
        }.frame(width: 360)
      }
      if !current.mapping! { Text(L("本配置的映射已关闭，开启右上方「映射」后生效。")).foregroundStyle(.orange) }
      if selected >= 1000 && selected < 1010 && !config.vendor.contains(scope.model) {
        Text(L("罗技专用按键需要先在「设备管理 → 硬件设置」中允许临时接管。")).foregroundStyle(.orange)
      }
    }
  }
  var buttonList: some View {
    Box(inset: 10) {
      ScrollView {
        VStack(spacing: 3) {
          ForEach(controls, id: \.self) { id in
            Button {
              selected = id
            } label: {
              HStack {
                Image(systemName: id < 2 && config.protect ? "lock" : "computermouse")
                  .foregroundStyle(Color.quiet)
                Text(MouseKey.name(id))
                Spacer()
                Text(current.plan(id).single.title).lineLimit(1).font(.callout).foregroundStyle(
                  Color.quiet)
              }.padding(.horizontal, 11).frame(height: 40).background(
                selected == id ? Color.action.opacity(0.12) : .clear,
                in: RoundedRectangle(cornerRadius: 10)
              ).contentShape(Rectangle())
            }.buttonStyle(.plain)
          }
        }.padding(.vertical, 9)
      }.frame(height: 444)
    }
  }
  var mappingDetail: some View {
    let plan = current.plan(selected)
    let locked = selected < 2 && config.protect
    return Box {
      HStack {
        Badge(
          symbol: selected == 3
            ? "chevron.left" : selected == 4 ? "chevron.right" : "computermouse", color: .blue,
          size: 37)
        Text(MouseKey.name(selected)).font(.sectionTitle)
        Spacer()
        Button(L("恢复继承")) {
          edit { p in
            let prefix = "\(selected):"
            p.actions = p.actions.filter { !$0.key.hasPrefix(prefix) }
            p.repeats = p.repeats.filter { !$0.key.hasPrefix(prefix) }
          }
        }.foregroundStyle(Color.textInk).disabled(locked)
      }.frame(height: 72)
      if locked {
        Hairline()
        Text(L("主键保护已开启。可在高级设置中解锁。")).foregroundStyle(Color.quiet).padding(.vertical, 20)
      } else {
        ForEach(0..<(selected >= 1010 ? 1 : 3), id: \.self) { i in
          Hairline()
          Button {
            editor = MouseEdit(scope: scope, key: selected, index: i)
          } label: {
            HStack {
              Text(selected >= 1010 ? L("滚动动作") : [L("单击"), L("双击"), L("长按")][i])
              Spacer()
              Text([plan.single, plan.double, plan.hold][i].title).lineLimit(1).foregroundStyle(
                Color.quiet)
              Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.quiet)
            }.frame(height: 57).contentShape(Rectangle())
          }
        }
        if selected < 1010 {
          Hairline()
          Setting(L("持续连发"), 60) {
            Toggle(
              L("持续连发"),
              isOn: Binding(
                get: { plan.repeating },
                set: { v in edit { $0.repeats[MouseKey.slot(selected)] = v } })
            )
            .disabled(!plan.single.repeatable || plan.hold != .run(.none) || selected < 2)
          }
        }
      }
    }
  }
  var gestureView: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        scopes
        Spacer()
        Text(L("启用手势"))
        Toggle(L("启用手势"), isOn: binding(\.gestures))
      }
      HStack(spacing: 16) {
        VStack(spacing: 18) {
          Text(L("按住触发键并移动鼠标")).font(.headline)
          DirectionPad(profile: current, selected: direction) { direction = $0 }
          Text(L("松开执行  ·  按 Esc 取消")).foregroundStyle(Color.quiet)
          Button(L("试用手势"), systemImage: "hand.draw") { trial = true }.buttonStyle(Pill())
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(
          Color.soft, in: RoundedRectangle(cornerRadius: 17))
        Box {
          Setting(L("触发按键"), 64) {
            Choice(
              L("触发按键"), binding(\.gestureButton),
              Array(Set(controls.filter { $0 >= 2 && $0 < 1010 } + [current.gestureButton!]))
                .sorted()
            ) { MouseKey.name($0) }
          }
          Hairline()
          Meter(
            name: L("触发距离"), value: binding(\.threshold), range: 8...160,
            display: "\(Int(current.threshold!)) pt", labelWidth: 66)
          Hairline()
          Setting(L("方向"), 64) {
            Label(MouseKey.directions[direction], systemImage: MouseKey.arrows[direction])
          }
          Hairline()
          Setting(L("执行动作"), 64) {
            Button((current.actions["g\(direction)"]?.title ?? L("未设置")) + " ›") {
              editor = MouseEdit(scope: scope, key: MouseKey.thumb, index: 0, direction: direction)
            }.foregroundStyle(Color.textInk)
          }
          Hairline()
          Setting(L("显示手势浮窗"), 64) { Toggle(L("手势浮窗"), isOn: binding(\.hud)) }
          Hairline()
          Setting(L("移动时固定指针"), 64) { Toggle(L("固定指针"), isOn: binding(\.freeze)) }
          Hairline()
          Setting("", 58) {
            Button(L("恢复默认")) {
              edit { p in
                p.actions = p.actions.filter { !$0.key.hasPrefix("g") }
                p.gestures = nil
                p.gestureButton = nil
                p.hud = nil
                p.freeze = nil
                p.threshold = nil
              }
            }.foregroundStyle(Color.textInk)
          }
        }.frame(width: 357)
      }.fixedSize(horizontal: false, vertical: true)
      if current.gestureButton! >= 1000 && !config.vendor.contains(scope.model) {
        Text(L("使用罗技独立手势键需开启硬件接管，也可以选中键或侧键。")).font(.callout).foregroundStyle(Color.quiet)
      }
    }
  }
}
struct GestureTrial: View {
  var profile: MouseProfile
  @State var selected: Int?
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack {
      Text(L("拖动试用，不执行动作")).font(.headline)
      DirectionPad(profile: profile, selected: selected) { selected = $0 }.contentShape(Rectangle())
        .gesture(
          DragGesture().onChanged { v in
            selected = MouseKey.direction(
              CGPoint(x: v.translation.width, y: v.translation.height),
              threshold: profile.threshold!)
          })
      Button(L("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
    }.padding(24)
  }
}
