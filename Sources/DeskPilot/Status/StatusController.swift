import SwiftUI

// A single timer and serial queue serve all visible items. Results from a previous
// layout or before sleep must never revive a disabled metric.
final class StatusController: NSObject, ObservableObject {
  @Published private(set) var history = History()
  @Published private(set) var energy = EnergyHistory()
  @Published private(set) var storageIssue = false
  private var ledger: EnergyLedger?
  private var prefs = BarPreferences()
  var pricing: EnergyTariff { prefs.pricing }
  var tracking: Bool { prefs.recording }
  func unavailable(_ key: Metric) -> String {
    if key == .cost && !pricing.valid { return "请在「用电统计」设置电价。" }
    return key.unavailable
  }
  func loadRecordedDays() {
    guard !tracking else { return }
    queue.async { [weak self] in
      guard let self, FileManager.default.fileExists(atPath: StatisticsDB.url.path) else { return }
      let recorded = self.ledger?.history ?? (try? EnergyLedger(readOnly: true).history)
      DispatchQueue.main.async {
        guard !self.tracking else { return }
        if let recorded { self.energy = recorded } else { self.storageIssue = true }
      }
    }
  }
  private func pauseLedger() {
    do { try ledger?.pause() } catch {
      DispatchQueue.main.async { [weak self] in self?.storageIssue = true }
    }
  }
  let batteries = BatteryMonitor()
  private var batteryItems = [String: NSStatusItem]()
  private var batteryObservations = [String: NSKeyValueObservation]()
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
    batteries.changed = { [weak self] in
      self?.objectWillChange.send()
      self?.updateBatteries()
    }
    if previous.devices != next.devices {
      close()
      reconcileBatteries()
      batteries.select(next.visibleDevices)
    }
    updateBatteries()
    if previous.groups != next.groups || previous.interval != next.interval {
      close()
      reconcile()
    }
    if previous.sampled != next.sampled || previous.interval != next.interval
      || previous.recording != next.recording || previous.tariff != next.tariff
    {
      var retained = previous.sampled.intersection(next.sampled)
      if previous.tariff != next.tariff { retained.remove(.cost) }
      history.points = history.points.filter { retained.contains($0.key) }
      history.readings = history.readings.filter { retained.contains($0.key) }
      history.pending = true
      schedule()
    }
    if previous.sampled != next.sampled || previous.visibleDevices != next.visibleDevices {
      center.removeObserver(self)
      if !next.sampled.isEmpty || !next.visibleDevices.isEmpty {
        center.addObserver(
          self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(
          self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
      } else {
        sleeping = false
      }
    }
    updateButtons()
  }
  func preview(_ history: History, energy: EnergyHistory = EnergyHistory()) {
    self.history = history
    self.energy = energy
  }
  @objc private func sleep() {
    sleeping = true
    batteries.pause(true)
    close()
    schedule()
  }
  @objc private func wake() {
    sleeping = false
    batteries.pause(false)
    history = History()
    updateButtons()
    schedule()
  }
  func stop() {
    batteryObservations.removeAll()
    batteries.pause(true)
    center.removeObserver(self)
    revision += 1
    timer?.invalidate()
    timer = nil
    close()
    observations.removeAll()
    queue.sync {
      pauseLedger()
      sampler = nil
    }
  }
  private func schedule() {
    timer?.invalidate()
    timer = nil
    revision += 1
    busy = false
    queue.async { [weak self] in self?.pauseLedger() }
    if sleeping || prefs.sampled.isEmpty {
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
    guard !busy, !sleeping, !prefs.sampled.isEmpty else { return }
    busy = true
    let version = revision
    let settings = prefs
    let enabled = settings.sampled
    queue.async { [weak self] in
      guard let self else { return }
      if self.sampler == nil { self.sampler = SystemSampler() }
      let now = ProcessInfo.processInfo.systemUptime
      var readings = self.sampler?.sample(enabled, at: now) ?? [:]
      let time = Date()
      let watts = readings[.power]?.value
      if enabled.contains(.cost), let watts,
        let cost = settings.pricing.hourly(watts: watts, at: time)
      {
        readings[.cost] = Reading(value: cost)
      }
      var failed = false
      if settings.recording {
        do {
          if self.ledger == nil { self.ledger = try EnergyLedger() }
          try self.ledger?.record(
            watts, at: time, tariff: settings.pricing, interval: settings.interval)
        } catch { failed = true }
      }
      let values = readings
      let recorded = self.ledger?.history
      let storageFailed = failed
      DispatchQueue.main.async {
        guard self.revision == version else { return }
        if settings.recording {
          if let recorded { self.energy = recorded }
          if self.storageIssue != storageFailed { self.storageIssue = storageFailed }
        }
        self.busy = false
        var next = self.history
        next.accept(values, enabled: enabled, at: now)
        self.history = next
        self.updateButtons()
      }
    }
  }

  static func key(_ group: [Metric]) -> String { BarPreferences.groupKey(group) }
  // AppKit supplies the status button margins. Only reserve the width of
  // the longest line here, with a common left edge for both transfer rates.
  private static let symbols: [String: NSImage] = {
    let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
    var result = [String: NSImage]()
    for name in Set(Metric.allCases.compactMap(\.barSymbol)) {
      if name == GraphicsCard.name {
        result[name] = GraphicsCard.image
        continue
      }
      result[name] = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(config)
    }
    return result
  }()
  static func images(history: History, preferences: BarPreferences) -> [NSImage] {
    preferences.groups.map { image($0, history: history, preferences: preferences) }
  }
  static func image(
    _ group: [Metric], history: History, preferences: BarPreferences = BarPreferences()
  ) -> NSImage {
    let gb = preferences.gigabytes
    let stacked = group.count == 2
    let symbol = group.first.flatMap { key in
      !stacked && preferences.usesIcon(key) ? key.barSymbol.flatMap { symbols[$0] } : nil
    }
    let labels = group.map { metric -> NSString in
      let sample = history.readings[metric]
      let icon = metric.network ? preferences.usesIcon(metric) : symbol != nil
      return (icon ? metric.iconValue(sample, gb: gb) : metric.label(sample, gb: gb))
        as NSString
    }
    let reference: String?
    let reserve: CGFloat
    switch group.first {
    case .memory where gb, .cost, .power:
      reference = nil
      reserve = symbol == nil ? 49 : 67
    case .cpu, .gpu, .disk, .memory:
      let full = Reading(value: 100)
      let metric = group[0]
      reference = symbol == nil ? metric.label(full, gb: gb) : metric.iconValue(full, gb: gb)
      reserve = 0
    case .upload, .download:
      reference = nil
      reserve = stacked ? 60 : 70
    default:
      reference = nil
      reserve = symbol == nil ? 67 : 50
    }
    return render(labels, symbol: symbol, mode: preferences.width, reference: reference, reserve: reserve)
  }

  static func batteryImage(_ device: BatteryDevice, level: Int?, mode: MetricWidth) -> NSImage {
    let symbol = device.text ? nil : NSImage(systemSymbolName: device.symbol, accessibilityDescription: nil)
    let prefix = symbol == nil ? String(device.name.prefix(8)) + " " : ""
    let value = level.map { "\($0)%" } ?? "—"
    return render([(prefix + value) as NSString], symbol: symbol, mode: mode,
      reference: prefix + "100%", reserve: 0)
  }

  private static func render(_ labels: [NSString], symbol: NSImage?, mode: MetricWidth,
    reference: String?, reserve: CGFloat) -> NSImage {
    let stacked = labels.count == 2
    let font = NSFont.monospacedDigitSystemFont(
      ofSize: stacked ? 10 : 12, weight: stacked ? .semibold : .medium)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
    let offset: CGFloat = symbol == nil ? 0 : 18
    let sizes = labels.map { $0.size(withAttributes: attrs) }
    // Scale the status item with the reading only in compact mode.
    let width: CGFloat
    let inset: CGFloat
    if mode == .compact {
      width = offset + ceil(sizes.map(\.width).max() ?? 0) + 2
      inset = 0
    } else {
      let measured = reference.map { offset + ceil(($0 as NSString).size(withAttributes: attrs).width) + 2 }
      width = (measured ?? 60) + (mode == .spacious ? 16 : 0)
      inset = max(0, floor((width - (measured ?? reserve)) / 2))
    }
    let available = width - inset - offset - 2
    let image = NSImage(size: NSSize(width: width, height: stacked ? 22 : 18), flipped: false) {
      _ in
      guard let context = NSGraphicsContext.current?.cgContext else { return false }
      context.saveGState()
      defer { context.restoreGState() }
      context.translateBy(x: inset, y: 0)
      if let symbol {
        let size = symbol.size
        let scale = min(16 / size.width, 16 / size.height)
        let w = size.width * scale
        let h = size.height * scale
        symbol.draw(in: NSRect(x: 9 - w / 2, y: 9 - h / 2, width: w, height: h))
      }
      for (i, text) in labels.enumerated() {
        let mid: CGFloat = stacked ? (i == 0 ? 16.5 : 5.5) : 9
        let scale = min(1, available / max(1, sizes[i].width))
        context.saveGState()
        context.translateBy(x: 1 + offset, y: mid)
        context.scaleBy(x: scale, y: scale)
        text.draw(at: NSPoint(x: 0, y: -sizes[i].height / 2), withAttributes: attrs)
        context.restoreGState()
      }
      return true
    }
    image.isTemplate = true
    return image
  }
  private func reconcileBatteries() {
    let visible = Set(prefs.visibleDevices.map(\.id))
    for (id, item) in batteryItems where !visible.contains(id) {
      batteryObservations[id] = nil
      NSStatusBar.system.removeStatusItem(item)
      batteryItems[id] = nil
    }
    for id in visible where batteryItems[id] == nil {
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      item.autosaveName = "DeskPilot.Battery." + id
      item.behavior = [.removalAllowed]
      item.isVisible = true
      item.button?.target = self
      item.button?.action = #selector(batteryClicked(_:))
      batteryItems[id] = item
      batteryObservations[id] = item.observe(\.isVisible, options: [.new]) { [weak self] item, _ in
        DispatchQueue.main.async { [weak self, weak item] in
          guard let self, let item, !item.isVisible, self.batteryItems[id] === item,
            let index = self.prefs.devices.firstIndex(where: { $0.id == id }) else { return }
          self.model?.barPrefs.devices[index].visible = false
        }
      }
    }
  }
  private func updateBatteries() {
    for device in prefs.visibleDevices {
      guard let button = batteryItems[device.id]?.button else { continue }
      let report = batteries.reports.first { $0.id == device.id }
      button.image = Self.batteryImage(device, level: report?.level, mode: prefs.width)
      let label = device.name + " · " + (report?.label ?? "未连接")
      button.toolTip = label
      button.setAccessibilityLabel(label)
    }
  }
  @objc private func batteryClicked(_ sender: NSStatusBarButton) {
    guard let device = prefs.visibleDevices.first(where: { batteryItems[$0.id]?.button === sender }) else { return }
    close()
    batteries.refresh()
    let panel = NSPopover()
    panel.behavior = .transient
    panel.contentViewController = NSHostingController(
      rootView: BatteryDetail(monitor: batteries, device: device) { [weak self] in
        self?.close()
        self?.model?.show(.status)
      })
    pop = panel
    panel.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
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
    let images = Self.images(history: history, preferences: prefs)
    for (group, image) in zip(prefs.groups, images) {
      guard let button = items[Self.key(group)]?.button else { continue }
      button.image = image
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
        self?.model?.show(group.first == .cost || group.first == .power ? .energy : .status)
      })
    pop = panel
    openGroup = group
    let event = NSApp.currentEvent?.type
    panel.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
    // AppKit initially focuses the only button. Leave focus on the popover
    // after a click so Tab can still reach the settings link with its ring.
    if event != .keyDown && event != .keyUp {
      DispatchQueue.main.async { [weak panel] in
        guard let panel, panel.isShown else { return }
        panel.contentViewController?.view.window?.makeFirstResponder(nil)
      }
    }
  }
}
