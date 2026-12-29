import SwiftUI

extension Preferences {
  mutating func migrateMouse() {
    guard mouseConfig == nil else { return }
    var c = MouseConfig()
    var g = MouseProfile(
      smooth: smooth, vertical: vertical, horizontal: horizontal, reverse: reverse, speed: speed,
      rate: rate, dead: dead, duration: duration,
      accelerate: MouseBoost(rawValue: accelerate?.rawValue ?? MouseBoost.none.rawValue),
      swap: MouseBoost(rawValue: swap?.rawValue ?? MouseBoost.none.rawValue),
      bypass: MouseBoost(rawValue: bypass?.rawValue ?? MouseBoost.none.rawValue), trigger: trigger, zoomMode: zoomMode,
      power: power, invertZoom: invertZoom, continuous: continuous, inertia: inertia, mapping: side)
    for (n, a) in [(3, back), (4, forward)] {
      let value: MouseAction
      switch a {
      case .back: value = .back
      case .forward: value = .forward
      case .pass: value = .native
      case .pin, .smooth:
        value = .run(
          .rule(Rule(name: a.rawValue, kind: .builtin, builtin: a == .pin ? .pin : .smooth)))
      }
      g.actions[MouseKey.slot(n)] = value
    }
    if zoom && !mouse {
      mouse = true
      g.smooth = false
      g.reverse = false
      g.mapping = false
    }
    c.profiles["|"] = g
    for id in exceptions { c.profiles["|" + id] = MouseProfile(smooth: false, reverse: false) }
    for (id, mode) in modes { c.profiles["|" + id, default: MouseProfile()].zoomMode = mode }
    mouseConfig = c
  }
  var mouseRuntime: MouseRuntime {
    MouseRuntime(
      mouse: mouse, zoom: zoom, media: display && media, config: mouseConfig ?? MouseConfig())
  }
  func preview(_ scope: MouseScope) -> ScrollSettings {
    ScrollSettings(mouseRuntime.config.resolved(scope))
  }
}

extension Model {
  var mouseConfig: MouseConfig {
    get { prefs.mouseConfig ?? MouseConfig() }
    set { prefs.mouseConfig = newValue }
  }
  func mouseEdit(_ scope: MouseScope, _ edit: (inout MouseProfile) -> Void) {
    var config = mouseConfig
    edit(&config.profiles[scope.id, default: MouseProfile()])
    if !scope.model.isEmpty,
      let name = wheel.devices.connected.first(where: { $0.id == scope.model })?.name
    {
      config.remembered[scope.model] = name
    }
    mouseConfig = config
  }
  func mouseValue<T>(_ scope: MouseScope, _ path: WritableKeyPath<MouseProfile, T?>) -> Binding<T> {
    Binding(
      get: { self.mouseConfig.resolved(scope)[keyPath: path]! },
      set: { value in self.mouseEdit(scope) { $0[keyPath: path] = value } })
  }
}
