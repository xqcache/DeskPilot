import SwiftUI

// A single timer and serial queue serve all visible items. Results from a previous
// layout or before sleep must never revive a disabled metric.
final class StatusController: NSObject, ObservableObject {
  @Published private(set) var history = History()
  private var prefs = BarPreferences()
  private var timer: Timer?
  private var items = [String: NSStatusItem]()
  private var observations = [String: NSKeyValueObservation]()
  private var pop: NSPopover?
  private var openGroup: [Metric]?
  private var revision = 0
  private var busy = false
  private var sleeping = false
  private let queue = DispatchQueue(label: "DeskPilot.Status.Sampling", qos: .utility)
  private var sampler: SystemSampler?
  private weak var model: Model?
  private var center: NotificationCenter { NSWorkspace.shared.notificationCenter }

  func configure(_ settings: BarPreferences, model: Model) {
    self.model = model
    let next = settings.valid ? settings : BarPreferences()
    guard next != prefs else { return }
    let previous = prefs
    prefs = next
    if previous.groups != next.groups || previous.interval != next.interval {
      close()
      reconcile()
    }
    if previous.enabled != next.enabled || previous.interval != next.interval {
      let retained = previous.enabled.intersection(next.enabled)
      history.points = history.points.filter { retained.contains($0.key) }
      history.readings = history.readings.filter { retained.contains($0.key) }
      history.pending = true
      center.removeObserver(self)
      if !next.enabled.isEmpty {
        center.addObserver(
          self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(
          self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
      } else {
        sleeping = false
      }
      schedule()
    }
    updateButtons()
  }
  func preview(_ history: History) { self.history = history }
  @objc private func sleep() {
    sleeping = true
    close()
    schedule()
  }
  @objc private func wake() {
    sleeping = false
    history = History()
    updateButtons()
    schedule()
  }
  func stop() {
    center.removeObserver(self)
    revision += 1
    timer?.invalidate()
    timer = nil
    close()
    observations.removeAll()
    queue.async { [weak self] in self?.sampler = nil }
  }
  private func schedule() {
    timer?.invalidate()
    timer = nil
    revision += 1
    busy = false
    if sleeping || prefs.enabled.isEmpty {
      queue.async { [weak self] in self?.sampler = nil }
      return
    }
    let tick = Timer(timeInterval: Double(prefs.interval), repeats: true) { [weak self] _ in
      self?.sample()
    }
    tick.tolerance = 0.1
    timer = tick
    RunLoop.main.add(tick, forMode: .common)
    sample()
  }
  private func sample() {
    guard !busy, !sleeping, !prefs.enabled.isEmpty else { return }
    busy = true
    let version = revision
    let enabled = prefs.enabled
    queue.async { [weak self] in
      guard let self else { return }
      if self.sampler == nil { self.sampler = SystemSampler() }
      let now = ProcessInfo.processInfo.systemUptime
      let values = self.sampler?.sample(enabled, at: now) ?? [:]
      DispatchQueue.main.async {
        guard self.revision == version else { return }
        self.busy = false
        var next = self.history
        next.accept(values, enabled: enabled, at: now)
        self.history = next
        self.updateButtons()
      }
    }
  }

  static func key(_ group: [Metric]) -> String { group.map(\.rawValue).joined(separator: "-") }
  static func width(_ group: [Metric], gb: Bool) -> CGFloat {
    if group.count == 2 { return 88 }
    switch group.first {
    case .memory: return gb ? 116 : 91
    case .disk: return 111
    case .upload, .download: return 113
    default: return 86
    }
  }
  static func image(_ group: [Metric], history: History, gb: Bool) -> NSImage {
    let stacked = group.count == 2
    let w = width(group, gb: gb)
    let h: CGFloat = stacked ? 22 : 18
    let labels = group.map { $0.label(history.readings[$0], gb: gb) }
    let image = NSImage(size: NSSize(width: w, height: h), flipped: false) { rect in
      for (i, line) in labels.enumerated() {
        let font = NSFont.monospacedDigitSystemFont(
          ofSize: stacked ? 10 : 13, weight: stacked ? .semibold : .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let text = line as NSString
        let size = text.size(withAttributes: attrs)
        let mid: CGFloat = stacked ? (i == 0 ? 16.5 : 5.5) : 9
        text.draw(
          at: NSPoint(x: round((w - size.width) / 2), y: round(mid - size.height / 2)),
          withAttributes: attrs)
      }
      return true
    }
    image.isTemplate = true
    return image
  }
  private func reconcile() {
    let active = Set(prefs.groups.map(Self.key))
    for (id, item) in items where !active.contains(id) { item.isVisible = false }
    for group in prefs.groups {
      let key = Self.key(group)
      if let item = items[key] {
        item.isVisible = true
        continue
      }
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      item.autosaveName = "DeskPilot.Status." + key
      item.behavior = [.removalAllowed]
      item.isVisible = true
      item.button?.target = self
      item.button?.action = #selector(clicked(_:))
      items[key] = item
      observations[key] = item.observe(\.isVisible, options: [.new]) { [weak self] item, _ in
        DispatchQueue.main.async { [weak self, weak item] in
          guard let self, let item, !item.isVisible, self.prefs.groups.contains(group) else {
            return
          }
          self.model?.barPrefs.enabled.subtract(group)
        }
      }
    }
  }
  private func updateButtons() {
    for group in prefs.groups {
      guard let button = items[Self.key(group)]?.button else { continue }
      button.image = Self.image(group, history: history, gb: prefs.gigabytes)
      let label = group.map { $0.title + " " + $0.value(history.readings[$0]?.value) }.joined(
        separator: "，")
      button.setAccessibilityLabel(label)
      button.toolTip = label
    }
  }
  private func close() {
    pop?.performClose(nil)
    pop = nil
    openGroup = nil
  }
  @objc private func clicked(_ sender: NSStatusBarButton) {
    guard let group = prefs.groups.first(where: { items[Self.key($0)]?.button === sender }) else {
      return
    }
    let hide = pop?.isShown == true && openGroup == group
    close()
    guard !hide else { return }
    let panel = NSPopover()
    panel.behavior = .transient
    panel.animates = false
    panel.contentViewController = NSHostingController(
      rootView: MetricPopover(feed: self, group: group, interval: prefs.interval) {
        [weak self] in
        self?.close()
        self?.model?.show(.status)
      })
    pop = panel
    openGroup = group
    panel.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
  }
}
