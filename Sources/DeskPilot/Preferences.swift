import Foundation

// App-level configuration keeps the existing flat backup format.
struct Preferences: Codable, Equatable {
  var mouseConfig: MouseConfig?
  var bar: BarPreferences?
  var remote: RemotePreferences?
  var mouse = false, zoom = false, keys = true, pin = false, display = true
  var smooth = true, reverse = false, horizontal = false, vertical = true
  var speed = 52.0, duration = 190.0
  var side = false, media = false, panelVolume = true
  var back = SideAction.back, forward = SideAction.forward
  var accelerate: Trigger? = .option
  var swap: Trigger? = .shift
  var bypass: Trigger?
  var dead = 0.0, rate = 1.0
  var exceptions = Set<String>()
  var trigger = Trigger.ctrl, zoomMode = ZoomMode.pinch
  var power = 1.0, invertZoom = false, continuous = false, inertia = false
  var modes: [String: ZoomMode] = [
    "com.google.Chrome": .off, "com.apple.finder": .keys, "com.apple.Terminal": .keys,
    "com.microsoft.VSCode": .keys, "com.apple.dt.Xcode": .keys, "org.kicad.kicad": .keys,
    "org.qt-project.assistant": .keys,
  ]
  var opacity = 0.96, clickThrough = false
  var theme = "跟随系统"
  func mode(_ id: String) -> ZoomMode { modes[id] ?? zoomMode }
}
