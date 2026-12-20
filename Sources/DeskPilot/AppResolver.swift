import AppKit
import CoreGraphics
import Foundation

/*
 * AppResolver —— 判断“鼠标指针下面的这个窗口属于哪个应用”
 *
 * 每条输入事件都要决定“该用哪份配置”，而配置是按应用存的，
 * 所以先要问出“现在针对的是哪个应用”。我们采用
 * **指针下方窗口所属的进程**（而不是前台应用），
 * 这样即便滚动的是背景窗口，也按那个窗口自己的应用来生效。
 *
 * 【做法】
 *   1. CGWindowListCopyWindowInfo 取屏幕上所有窗口（按前后顺序排列，越靠前越在上面）；
 *   2. 挑第一个 layer == 0 且矩形包含指针点的窗口
 *      （layer 0 = 普通窗口层，会自动排除菜单栏、状态栏、浮层等）；
 *   3. 用它的 owner PID 查出 Bundle ID。
 *
 * 【坐标系】CGEvent.location 与 kCGWindowBounds 都是
 * “主屏左上角为原点、y 向下”的全局坐标，两者可直接比较。
 *
 * 【性能】事件回调是热路径，窗口列表用短 TTL 缓存（默认 150ms），
 * 一次滚动最多只触发少数几次枚举。
 *
 * 【取不到时】返回 nil，调用方回退到“全局默认”配置，不会出错。
 */
enum AppResolver {
  /* 屏幕上的一个窗口（只留我们判定需要的字段，便于单元测试）。 */
  struct WindowCandidate: Equatable {
    let pid: pid_t /* 所属进程 */
    let layer: Int32 /* 窗口层级：0 = 普通窗口 */
    var number: CGWindowID = 0
    let bounds: CGRect /* 屏幕坐标下的矩形 */
  }

  /* 窗口列表缓存有效期（秒）。 */
  private static let listTTL: TimeInterval = 0.15

  /*
   * 缓存放在一个“引用类型 + 自带锁”的小对象里：
   * Swift 6 要求共享的可变状态必须可证明线程安全，
   * 直接写 static var 会被编译器拒绝；改成 static let 指向一个
   * 自己负责加锁的 @unchecked Sendable 类，就既安全又合法。
   */
  private final class WindowCache: @unchecked Sendable {
    private let lock = NSLock()
    private let ttl: TimeInterval
    private var list: [WindowCandidate] = []
    private var at: TimeInterval = 0

    init(ttl: TimeInterval) {
      self.ttl = ttl
    }

    /* 缓存有效就直接返回，过期才调 produce 去系统取。 */
    func value(producing produce: () -> [WindowCandidate]) -> [WindowCandidate] {
      let now = ProcessInfo.processInfo.systemUptime

      lock.lock()
      if at > 0 && now - at < ttl {
        let cached = list
        lock.unlock()
        return cached
      }
      lock.unlock()

      let fresh = produce()

      lock.lock()
      list = fresh
      at = now
      lock.unlock()
      return fresh
    }

    func reset() {
      lock.lock()
      list = []
      at = 0
      lock.unlock()
    }
  }

  private static let cache = WindowCache(ttl: listTTL)

  /*
   * 纯函数：在“从前到后”的窗口列表里，挑第一个 layer==0 且包含该点的窗口。
   * 单独抽出来是为了不用起真实窗口就能测。
   */
  static func pickWindowPID(_ windows: [WindowCandidate], at point: CGPoint) -> pid_t? {
    for window in windows where window.layer == 0 && window.bounds.contains(point) {
      return window.pid
    }
    return nil
  }

  /* 读取系统窗口列表并转换成 WindowCandidate（失败返回空数组）。 */
  static func windowsOnScreen() -> [WindowCandidate] {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard
      let raw = CGWindowListCopyWindowInfo(options, kCGNullWindowID)
        as? [[String: Any]]
    else {
      return []
    }

    var result: [WindowCandidate] = []
    result.reserveCapacity(raw.count)
    for entry in raw {
      guard let pidNumber = entry[kCGWindowOwnerPID as String] as? NSNumber,
        let layerNumber = entry[kCGWindowLayer as String] as? NSNumber,
        let bounds = parseBounds(entry[kCGWindowBounds as String])
      else {
        continue
      }
      result.append(
        WindowCandidate(
          pid: pid_t(pidNumber.int32Value),
          layer: layerNumber.int32Value,
          number: (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value ?? 0,
          bounds: bounds))
    }
    return result
  }

  /*
   * 解析 kCGWindowBounds。
   * 它是一个字典，键为 X / Y / Width / Height（这就是系统给的矩形定义）。
   */
  private static func parseBounds(_ value: Any?) -> CGRect? {
    guard let dict = value as? [String: Any],
      let x = dict["X"] as? NSNumber,
      let y = dict["Y"] as? NSNumber,
      let width = dict["Width"] as? NSNumber,
      let height = dict["Height"] as? NSNumber
    else {
      return nil
    }
    return CGRect(
      x: x.doubleValue, y: y.doubleValue,
      width: width.doubleValue, height: height.doubleValue)
  }

  /* 带缓存的窗口列表（只在缓存过期时才真正调用系统 API）。 */
  static func listWithCache() -> [WindowCandidate] {
    cache.value(producing: windowsOnScreen)
  }

  /*
   * 总入口：给一个屏幕坐标点，返回该点处窗口所属应用的 Bundle ID。
   * 取不到（桌面、菜单栏、我们自己的窗口、无 Bundle ID 的进程）→ nil。
   */
  static func bundleIdentifier(at point: CGPoint) -> String? {
    let list = listWithCache()

    guard let pid = pickWindowPID(list, at: point) else {
      return nil
    }
    /* 指针落在我们自己的窗口上 → 不套用规则，回退全局。 */
    guard pid != getpid() else {
      return nil
    }
    return bundleIdentifier(of: pid)
  }

  /* PID → Bundle ID（查不到返回 nil，交给调用方回退全局）。 */
  static func bundleIdentifier(of pid: pid_t) -> String? {
    guard let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
      !bundleID.isEmpty
    else {
      return nil
    }
    return bundleID
  }

  /*
   * 启动自检：拿“最前面的普通窗口”的中心点走一遍完整链路
   * （窗口列表解析 → 选中窗口 → PID 查 Bundle ID）。
   * 只用于写日志，方便一眼看出识别链路在本机是否正常。
   */
  static func selfCheck() -> (detail: String, bundleID: String?) {
    let list = windowsOnScreen()
    guard let front = list.first(where: { $0.layer == 0 }) else {
      return ("屏幕上没有普通窗口", nil)
    }

    let point = CGPoint(x: front.bounds.midX, y: front.bounds.midY)
    let picked = pickWindowPID(list, at: point)
    let bundleID = bundleIdentifier(at: point)

    let detail =
      "最前面窗口 pid=\(front.pid) 中心=(\(Int(point.x)),\(Int(point.y))) "
      + "选中pid=\(picked.map(String.init) ?? "nil") bundle=\(bundleID ?? "nil")"
    return (detail, bundleID)
  }

  /* 测试用：清空缓存，避免上一次的结果影响断言。 */
  static func resetCache() {
    cache.reset()
  }
}
