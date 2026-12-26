import SwiftUI

private struct ScrollSurface: NSViewRepresentable {
  let change: (Double) -> Void
  final class Surface: NSView {
    var handle: ((Double) -> Void)?
    override func scrollWheel(with event: NSEvent) {
      let delta = event.scrollingDeltaY
      handle?(event.hasPreciseScrollingDeltas ? delta / 32 : delta)
    }
    override func magnify(with event: NSEvent) {
      handle?(event.magnification * 8)
    }
  }
  func makeNSView(context: Context) -> Surface { Surface() }
  func updateNSView(_ view: Surface, context: Context) { view.handle = change }
}

struct WheelPreview: View {
  let zoom: Bool
  let prefs: ScrollSettings
  @State private var amount = 1.0
  @Environment(\.colorScheme) var scheme
  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      HStack {
        Text(zoom ? "缩放预览" : "滚动预览").font(.sectionTitle)
        Spacer()
        Button("重置", systemImage: "arrow.counterclockwise") { amount = 1 }.buttonStyle(.plain)
          .foregroundStyle(Color.textInk).font(.system(size: 13, weight: .medium))
      }.frame(height: 20)
      Box(inset: 12) {
        VStack(spacing: 0) {
          ZStack {
            if zoom {
              Color.soft
            } else {
              VStack(spacing: 0) {
                Color.pilot(0x8BC5FC, 0x111736)
                Color.pilot(0x143465, 0x143465)
              }
            }
            Art(scheme == .dark ? "Dusk" : "Lake")
              .frame(width: 264, height: 319)
              .scaleEffect(zoom ? amount : 1.0)
              .offset(y: zoom ? 0 : (amount - 1) * 0.44)
            if !zoom {
              Capsule().fill(.white.opacity(0.3)).frame(width: 4, height: 275)
                .overlay {
                  Capsule().fill(.white).frame(width: 4, height: 68).offset(y: -(amount - 1) / 3)
                }
                .offset(x: 122)
            }
            ScrollSurface { adjust($0) }
            if zoom {
              HStack(spacing: 13) {
                Button("−") { adjust(-1) }.help("减小")
                Text("\(Int((amount*100).rounded()))%").monospacedDigit().frame(width: 48)
                Button("+") { adjust(1) }.help("增大")
              }.buttonStyle(.plain).foregroundStyle(.white).font(
                .system(size: 14, weight: .semibold)
              ).padding(.horizontal, 13).frame(height: 32).background(
                .black.opacity(0.5), in: Capsule()
              ).offset(y: 117)
            }
          }.frame(width: 264, height: 319).clipShape(RoundedRectangle(cornerRadius: 12))
          Image(systemName: zoom ? "plus.magnifyingglass" : "computermouse").font(.system(size: 20))
            .foregroundStyle(Color.action).padding(.top, 16)
          Text(zoom ? "在图中滚动，试试缩放" : "在图中滚动，感受变化").font(.system(size: 14, weight: .semibold))
            .padding(.top, 10)
          Text(zoom ? "预览时无需按住触发键" : "调整左侧参数后即可试用").foregroundStyle(Color.quiet).font(
            .system(size: 12.5)
          ).padding(.top, 6)
        }.padding(.top, 12).padding(.bottom, 16)
      }
    }
  }
  func adjust(_ step: Double) {
    if zoom {
      withAnimation(.easeOut(duration: 0.1)) {
        amount = min(3, max(0.2, amount + step * prefs.power * (prefs.invertZoom ? -0.1 : 0.1)))
      }
    } else {
      let px = step * prefs.speed * prefs.rate * (prefs.reverse ? -1 : 1)
      if abs(px) < prefs.dead { return }
      withAnimation(prefs.smooth ? .easeOut(duration: prefs.duration / 1000) : nil) {
        amount = min(300, max(-300, amount + px))
      }
    }
  }
}
