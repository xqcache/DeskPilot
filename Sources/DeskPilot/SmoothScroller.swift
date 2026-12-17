import Foundation

/*
 * SmoothScroller —— 平滑滚动的“动画状态机”
 *
 * 【解决什么问题】
 * 传统滚轮一次只产生一个跳变事件（比如一下滚 100 像素），画面生硬。
 * 我们把这一跳拆成很多小步，在约 200 毫秒内逐渐滚出去，形成顺滑的手感。
 *
 * 【曲线：指数衰减（ease-out）】
 * 先快速滚掉大部分，再慢慢滚完剩下的，像有惯性一样。
 * 剩余量按 e^(-t/τ) 衰减，τ（tau）是时间常数，越大越慢；
 * 界面上的“动画时长”按 时长 = 3τ 换算（3τ 后剩余约 5%，肉眼看不出来）。
 *
 * 纯值类型、纯计算，便于单元测试。
 */
struct SmoothScroller {
  private var pendingPx: Double = 0
  private var tauMs: Double = 1

  /* 当剩余量小于这个阈值时，一次把剩下的滚完，避免无限逼近。 */
  private static let flushEpsilonPx = 0.01
  private static let tauDivisor = 3.0

  /* 设置动画时长（毫秒）。低于下限则按下限，保证不会“瞬移”。 */
  mutating func configure(durationMs: Double) {
    let duration = max(durationMs, 10.0)
    tauMs = duration / Self.tauDivisor
  }

  /* 追加一段待滚动像素（正负表示方向，可累加）。 */
  mutating func feed(_ px: Double) {
    pendingPx += px
  }

  /*
   * 前进 dtMs 毫秒，返回本步应滚出的像素。
   * 剩余量 R(t) = R0·e^(-t/τ)，dt 内滚出量为 R0·(1 - e^(-dt/τ))。
   */
  mutating func advance(dtMs: Double) -> Double {
    guard isActive else {
      return 0
    }
    let decay = exp(-dtMs / tauMs)
    var step = pendingPx * (1 - decay)

    if abs(pendingPx - step) < Self.flushEpsilonPx {
      step = pendingPx /* 把最后的零头一次滚完 */
    }
    pendingPx -= step
    return step
  }

  /* 是否还有没滚完的量。 */
  var isActive: Bool {
    abs(pendingPx) >= Self.flushEpsilonPx
  }

  /* 清空（停止引擎或重启时用）。 */
  mutating func reset() {
    pendingPx = 0
  }

  /* 当前还剩多少像素（主要给测试用）。 */
  var pending: Double {
    pendingPx
  }
}
