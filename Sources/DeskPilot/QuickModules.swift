import SwiftUI

// The divider is part of the order so moving it never loses a module.
enum QuickModule: String, CaseIterable {
  case pin, bluetooth, display, more, mouse, remote

  var title: String {
    switch self {
    case .pin: L("窗口置顶")
    case .bluetooth: L("蓝牙设备")
    case .display: L("显示器")
    case .more: L("更多控制")
    case .mouse: L("鼠标增强")
    case .remote: L("遥控器")
    }
  }

  var symbol: String {
    switch self {
    case .pin: "pin.fill"
    case .bluetooth: "wave.3.right"
    case .display: "sun.max"
    case .more: "chevron.down"
    case .mouse: "computermouse"
    case .remote: "av.remote"
    }
  }
}

struct QuickLayout: Equatable {
  private(set) var order: [QuickModule] = []

  init(_ saved: String = "") {
    let known = saved.split(separator: ",").compactMap { QuickModule(rawValue: String($0)) }
    for item in known + QuickModule.allCases where !order.contains(item) { order.append(item) }
  }

  var storage: String { order.map(\.rawValue).joined(separator: ",") }

  func visible(expanded: Bool, display: Bool, remote: Bool) -> [QuickModule] {
    var result: [QuickModule] = []
    for item in order {
      if (item == .display && !display) || (item == .remote && !remote) { continue }
      result.append(item)
      if item == .more && !expanded { break }
    }
    return result
  }

  func moving(_ item: QuickModule, by steps: Int) -> Self {
    guard let from = order.firstIndex(of: item) else { return self }
    let to = min(order.count - 1, max(0, from + steps))
    var next = self
    next.order.remove(at: from)
    next.order.insert(item, at: to)
    return next
  }
}

struct QuickModuleEditor: View {
  @State var draft: QuickLayout
  let cancel: () -> Void
  let save: (QuickLayout) -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @GestureState private var drag: (item: QuickModule, distance: CGFloat)?
  private let step: CGFloat = 38

  var body: some View {
    VStack(spacing: 10) {
      HStack {
        Text(L("模块排序")).font(.headline)
        Spacer()
        Button(L("恢复默认")) { draft = QuickLayout() }.buttonStyle(InlineAction())
        Button(L("取消"), action: cancel).buttonStyle(InlineAction())
        Button(L("完成")) { save(draft) }.buttonStyle(DashboardAction())
      }
      Text(L("拖动调整顺序。「更多控制」下方的模块默认收起。"))
        .font(.system(size: 12)).foregroundStyle(Color.dashboardNote)
        .frame(maxWidth: .infinity, alignment: .leading)
      VStack(spacing: 4) {
        ForEach(draft.order, id: \.self) { item in
          editorRow(item)
        }
      }
      .coordinateSpace(name: "moduleOrder")
    }
  }

  // Keep the gesture on its original row. Only the neighbours move to show
  // the insertion gap, and a cancelled gesture leaves the draft untouched.
  private func editorRow(_ item: QuickModule) -> some View {
    let index = draft.order.firstIndex(of: item) ?? 0
    let active = drag?.item == item
    let preview = drag.map { draft.moving($0.item, by: steps($0.distance)) } ?? draft
    let shift = (preview.order.firstIndex(of: item) ?? index) - index
    let isDivider = item == .more
    return HStack(spacing: 4) {
      HStack(spacing: 10) {
        Image(systemName: "line.3.horizontal").foregroundStyle(Color.dashboardNote)
        Image(systemName: item.symbol).frame(width: 18)
        Text(item.title).fontWeight(.medium)
        if isDivider { Rectangle().fill(.primary.opacity(0.25)).frame(height: 1) }
        Spacer(minLength: 0)
      }
      .padding(.leading, 10).frame(maxHeight: .infinity).contentShape(Rectangle())
      .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("moduleOrder"))
        .updating($drag) { value, state, _ in
          let low = -CGFloat(index) * step
          let high = CGFloat(draft.order.count - index - 1) * step
          state = (item, min(high, max(low, value.translation.height)))
        }
        .onEnded { value in draft = draft.moving(item, by: steps(value.translation.height)) })
      arrow(item, -1, disabled: index == 0)
      arrow(item, 1, disabled: index == draft.order.count - 1)
    }
    .padding(.trailing, 5).frame(height: step - 4)
    .background(.primary.opacity(active ? 0.2 : isDivider ? 0.13 : 0.06),
                in: RoundedRectangle(cornerRadius: 9))
    .zIndex(active ? 1 : 0)
    .offset(y: active ? drag?.distance ?? 0 : CGFloat(shift) * step)
    .animation(reduceMotion || drag == nil || active ? nil : .easeOut(duration: 0.12), value: shift)
  }

  private func steps(_ distance: CGFloat) -> Int { Int((distance / step).rounded()) }

  private func arrow(_ item: QuickModule, _ delta: Int, disabled: Bool) -> some View {
    let label = (delta < 0 ? L("上移") : L("下移")) + item.title
    return Button {
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
        draft = draft.moving(item, by: delta)
      }
    } label: {
      Image(systemName: delta < 0 ? "chevron.up" : "chevron.down")
        .font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 26)
        .contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(disabled).opacity(disabled ? 0.35 : 1)
      .accessibilityLabel(label).help(label)
  }
}
