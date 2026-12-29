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
    if key == .cost && !pricing.valid { return L("请在「用电统计」设置电价。") }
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
  let recentRanking = RecentRanking<NetworkRanking>()
  let recentGPU = RecentRanking<[RankedProcess]>()
  let drives = DriveMonitor()
  private var driveItems = [String: NSStatusItem]()
  private var driveObservations = [String: NSKeyValueObservation]()
  let batteries = BatteryMonitor()
  private var batteryItems = [String: NSStatusItem]()
  private var batteryObservations = [String: NSKeyValueObservation]()
  private var timer: Timer?
  private var items = [String: NSStatusItem]()
  private var observations = [String: NSKeyValueObservation]()
  private var pop: NSPopover?
  private var revision = 0
  private var busy = false
  @Published private(set) var isPaused = false
  private var systemSleeping = false
  private var sleeping: Bool { systemSleeping || isPaused }
  func setPaused(_ value: Bool) {
    guard value != isPaused else { return }
    isPaused = value
    updateActivity()
  }
  private let queue = DispatchQueue(label: "DeskPilot.Status.Sampling", qos: .utility)
  private var sampler: SystemSampler?
  private weak var model: Model?
  private var center: NotificationCenter { NSWorkspace.shared.notificationCenter }

  static let gauges: Set<Metric> = [.cpu, .gpu, .memory, .disk]
  // Temperature is part of each processor gauge and its detail view, even
  // without a separate menu bar item. Borrow any readings already sampled.
  static func dashboardSupplement(for sampled: Set<Metric>) -> Set<Metric> {
    gauges.union([.cpuTemp, .gpuTemp]).subtracting(sampled)
  }
  private var dashboardVisible = false
  private var supplement: Set<Metric> {
    dashboardVisible ? Self.dashboardSupplement(for: prefs.sampled) : []
  }
  private var needsTimer: Bool { !prefs.sampled.isEmpty || !supplement.isEmpty }
  private var dashboardRevision = 0
  private var dashboardBusy = false
  private var dashboardSampler: SystemSampler?
  @Published private var extra = History()
  var dashboardHistory: History {
    guard !supplement.isEmpty else { return history }
    var combined = history
    combined.readings.merge(extra.readings) { current, _ in current }
    combined.points.merge(extra.points) { current, _ in current }
    combined.now = max(history.now, extra.now)
    combined.pending = extra.pending
    return combined
  }

  func setDashboardVisible(_ visible: Bool) {
    guard visible != dashboardVisible else { return }
    dashboardVisible = visible
    observeSleep()
    resetDashboard()
    if prefs.sampled.isEmpty {
      schedule()
    } else if visible {
      sampleDashboard()
    }
  }

  private func resetDashboard() {
    recentRanking.store(nil)
    recentGPU.store(nil)
    dashboardRevision += 1
    dashboardBusy = false
    extra = History()
    queue.async { [weak self] in self?.dashboardSampler = nil }
  }

  private func sampleDashboard() {
    let keys = supplement
    guard !sleeping, !dashboardBusy, !keys.isEmpty else { return }
    dashboardBusy = true
    let version = dashboardRevision
    queue.async { [weak self] in
      guard let self else { return }
      let sampler = self.dashboardSampler ?? SystemSampler()
      self.dashboardSampler = sampler
      let now = ProcessInfo.processInfo.systemUptime
      let values = sampler.sample(keys, at: now)
      DispatchQueue.main.async {
        guard self.dashboardRevision == version else { return }
        self.dashboardBusy = false
        self.extra.accept(values, enabled: keys, at: now)
      }
    }
  }

  func configure(_ settings: BarPreferences, model: Model) {
    self.model = model
    let next = settings.valid ? settings : BarPreferences()
    guard next != prefs else { return }
    let previous = prefs
    prefs = next
    drives.changed = { [weak self] in
      self?.objectWillChange.send()
      self?.updateDrives()
    }
    if previous.drives != next.drives { drives.select(next.drives) }
    updateDrives()
    batteries.changed = { [weak self] in
      self?.objectWillChange.send()
      self?.updateBatteries()
    }
    if previous.devices != next.devices || previous.barDevices != next.barDevices {
      close()
      reconcileBatteries()
      batteries.select(next.monitoredDevices)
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
      if dashboardVisible { resetDashboard() }
      schedule()
    }
    if previous.sampled != next.sampled || previous.monitoredDevices != next.monitoredDevices || previous.drives != next.drives {
      observeSleep()
    }
    updateButtons()
  }
  private func observeSleep() {
    center.removeObserver(self)
    if needsTimer || !prefs.monitoredDevices.isEmpty || prefs.drives.contains(where: { $0.visible }) {
      center.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
      center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
    } else {
      systemSleeping = false
    }
  }
  func preview(_ history: History, energy: EnergyHistory = EnergyHistory()) {
    self.history = history
    self.energy = energy
  }
  @objc private func sleep() {
    systemSleeping = true
    updateActivity()
  }
  @objc private func wake() {
    systemSleeping = false
    updateActivity()
  }
  private func updateActivity() {
    batteries.pause(sleeping)
    drives.pause(sleeping)
    if sleeping {
      resetDashboard()
      close()
    } else {
      history = History()
      updateButtons()
    }
    schedule()
  }
  func stop() {
    dashboardVisible = false
    resetDashboard()
    drives.pause(true)
    driveObservations.removeAll()
    for item in driveItems.values { NSStatusBar.system.removeStatusItem(item) }
    driveItems.removeAll()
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
    if sleeping || !needsTimer {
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
    sampleDashboard()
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
  static func sidePadding(for mode: MetricWidth) -> CGFloat? {
    switch mode {
    case .compact: return 2
    case .comfortable: return 3
    case .spacious: return nil
    }
  }

  // AppKit adds margins even to fixed-length items. Adjust only its alignment
  // rect, leaving the template, hit handling and individual drag targets intact.
  static func display(_ image: NSImage, on button: NSStatusBarButton, mode: MetricWidth) {
    if let padding = sidePadding(for: mode) {
      // Measure the previous image and its button together, even when switching
      // from a different width. A first image lets AppKit establish its margins.
      if button.image == nil { button.image = image.copy() as? NSImage }
      if let previous = button.image {
        let margin = (button.bounds.width - previous.size.width) / 2
        let inset = min(8 - padding, max(0, margin - padding))
        image.alignmentRect = NSRect(origin: .zero, size: image.size).insetBy(dx: inset, dy: 0)
      }
    }
    button.image = image
  }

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
    if group.count == 2 {
      return stackedRates(group, history: history, preferences: preferences)
    }
    guard let metric = group.first else { return NSImage(size: .zero) }
    if preferences.presentation == .text {
      return BarArtwork.text(metric, sample: history.readings[metric], preferences: preferences)
    }
    var symbol = preferences.usesIcon(metric) ? metric.barSymbol.flatMap { symbols[$0] } : nil
    let sample = history.readings[metric]
    let color = preferences.presentation == .gauges && preferences.usesIcon(metric)
    if color, let original = symbol {
      symbol = BarArtwork.glyph(metric, value: sample?.value, fallback: original)
    }
    let icon = metric.network ? preferences.usesIcon(metric) : symbol != nil
    let (prefix, value) = icon
      ? ("", metric.iconValue(sample, gb: gb)) : metric.labelParts(sample, gb: gb)
    let reference: String?
    let reserve: CGFloat
    switch metric {
    case .memory where gb, .cost, .power:
      reference = nil
      reserve = symbol == nil ? 49 : 67
    case .cpu, .gpu, .disk, .memory:
      let full = Reading(value: 100)
      reference = symbol == nil ? metric.label(full, gb: gb) : metric.iconValue(full, gb: gb)
      reserve = 0
    case .upload, .download:
      reference = nil
      reserve = 70
    default:
      reference = nil
      reserve = symbol == nil ? 67 : 50
    }
    return render(prefix: prefix, value: value, symbol: symbol, mode: preferences.width,
      reference: reference, reserve: reserve, metric: metric, color: color)
  }

  static func batteryImage(_ device: BatteryDevice, level: Int?, mode: MetricWidth,
    style: BarStyle = .symbols) -> NSImage {
    var symbol = device.text || style == .text ? nil : NSImage(systemSymbolName: device.symbol, accessibilityDescription: nil)
    let color = style == .gauges && symbol != nil
    if color, let original = symbol {
      symbol = BarArtwork.glyph(nil, value: level.map { Double($0) }, fallback: original,
                               mouse: device.symbol == "computermouse")
    }
    let prefix = symbol == nil ? String(device.name.prefix(8)) + " " : ""
    let value = level.map { "\($0)%" } ?? "—"
    return render(prefix: prefix, value: value, symbol: symbol, mode: mode,
      reference: prefix + "100%", reserve: 0, color: color)
  }

  private static let rateFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)
  private static func stackedRates(
    _ group: [Metric], history: History, preferences: BarPreferences
  ) -> NSImage {
    let color = preferences.presentation == .gauges && group.contains(where: preferences.usesIcon)
    let attrs: [NSAttributedString.Key: Any] = [
      .font: rateFont, .foregroundColor: color ? NSColor.labelColor : NSColor.black,
    ]
    func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: attrs).width }
    let prefixes = group.map { key in
      preferences.usesIcon(key)
        ? (key == .upload ? "↑" : "↓") : (key == .upload ? L("上传") : L("下载"))
    }
    func line(_ prefix: String, _ speed: String) -> String {
      (prefix + " " + speed).replacingOccurrences(of: " ", with: "\u{2009}")
    }
    let rows = zip(prefixes, group).map { prefix, key in
      line(prefix, Metric.speed(history.readings[key]?.value, short: true))
    }
    // Reserve trailing space only. Each row flows from the same left edge.
    let compact = preferences.width == .compact
    let inset: CGFloat = compact ? 0 : (preferences.width == .spacious ? 9 : 1)
    let fixed = prefixes.map { width(line($0, "8888 MB/s")) }.max() ?? 0
    let contentWidth = compact ? min(fixed, rows.map(width).max() ?? 0) : fixed
    let size = NSSize(width: ceil(contentWidth) + 2 * inset, height: 22)
    let image = NSImage(size: size, flipped: false) { _ in
      for (i, row) in rows.enumerated() {
        let origin = NSPoint(x: inset, y: i == 0 ? 11 : 0)
        let text = NSMutableAttributedString(string: row, attributes: attrs)
        if color && preferences.usesIcon(group[i]) {
          text.addAttribute(.foregroundColor, value: BarArtwork.tint(group[i]), range: NSRange(location: 0, length: 1))
        }
        let scale = min(1, ceil(contentWidth) / max(1, width(row)))
        if scale < 1, let context = NSGraphicsContext.current?.cgContext {
          context.saveGState()
          context.translateBy(x: inset, y: origin.y + 5.5)
          context.scaleBy(x: scale, y: scale)
          text.draw(at: NSPoint(x: 0, y: -5.5))
          context.restoreGState()
        } else {
          text.draw(at: origin)
        }
      }
      return true
    }
    image.isTemplate = !color
    return image
  }

  private static func render(prefix: String, value: String, symbol: NSImage?, mode: MetricWidth,
    reference percentageReference: String?, reserve: CGFloat, metric: Metric? = nil, color: Bool = false) -> NSImage {
    let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color ? NSColor.labelColor : NSColor.black]
    let offset: CGFloat = symbol == nil ? 0 : 18
    // Center only the reading in the full-scale slot. Keep the leading label
    // or symbol anchored when the number of digits changes.
    let fullScale = percentageReference != nil || metric == .power
    let centered = mode == .comfortable && fullScale
    let leading = (centered ? prefix : "") as NSString
    let leadingSize = leading.size(withAttributes: attrs)
    let text = (centered ? value : prefix + value) as NSString
    let size = text.size(withAttributes: attrs)
    let padding: CGFloat = mode == .compact || centered ? 0 : 1
    let width: CGFloat
    let inset: CGFloat
    if mode == .spacious {
      let measured = percentageReference.map {
        offset + ceil(($0 as NSString).size(withAttributes: attrs).width) + 2
      }
      width = (measured ?? 60) + 16
      inset = max(0, floor((width - (measured ?? reserve)) / 2))
    } else {
      // Cap the live width at the same slot used by comfortable mode.
      let fixed: CGFloat
      if let percentageReference {
        fixed = offset + ceil((percentageReference as NSString).size(withAttributes: attrs).width)
      } else if metric?.network == true {
        fixed = 60
      } else {
        let sample: String
        switch metric {
        case .memory: sample = "88.8 GB"
        case .power: sample = Metric.power.value(888.8)
        case .cost: sample = symbol == nil ? "¥0.888/h" : "0.888/h"
        default: sample = "88°C"
        }
        let measured = ((prefix + sample) as NSString).size(withAttributes: attrs).width
        fixed = max(60, offset + ceil(measured) + (fullScale ? 0 : 2))
      }
      width = mode == .compact ? min(fixed, offset + ceil(size.width)) : fixed
      inset = 0
    }
    let valueStart = offset + leadingSize.width
    let available = width - inset - valueStart - 2 * padding
    let valueX = valueStart + (centered ? max(0, available - size.width) / 2 : 0)
    let image = NSImage(size: NSSize(width: width, height: 18), flipped: false) {
      _ in
      guard let context = NSGraphicsContext.current?.cgContext else { return false }
      context.saveGState()
      defer { context.restoreGState() }
      context.translateBy(x: inset + padding, y: 0)
      if let symbol {
        let size = symbol.size
        let scale = min(16 / size.width, 16 / size.height)
        let w = size.width * scale
        let h = size.height * scale
        symbol.draw(in: NSRect(x: 8 - w / 2, y: 9 - h / 2, width: w, height: h))
      } else if leading.length > 0 {
        leading.draw(at: NSPoint(x: 0, y: 9 - leadingSize.height / 2), withAttributes: attrs)
      }
      let scale = min(1, available / max(1, size.width))
      context.translateBy(x: valueX, y: 9)
      context.scaleBy(x: scale, y: scale)
      let origin = NSPoint(x: 0, y: -size.height / 2)
      if color, let metric, metric.network {
        let line = NSMutableAttributedString(string: text as String, attributes: attrs)
        line.addAttribute(.foregroundColor, value: BarArtwork.tint(metric), range: NSRange(location: 0, length: 1))
        line.draw(at: origin)
      } else {
        text.draw(at: origin, withAttributes: attrs)
      }
      return true
    }
    image.isTemplate = !color
    return image
  }
  func toggleDrive(_ device: DriveDevice) {
    guard let model else { return }
    if let index = model.barPrefs.drives.firstIndex(where: { $0.id == device.id }) {
      model.barPrefs.drives[index].visible.toggle()
    } else {
      model.barPrefs.drives.append(device)
    }
  }

  static func driveImage(_ drive: DriveDevice, report: DriveReport?, prefs: BarPreferences) -> NSImage {
    var icon = prefs.presentation == .text ? nil : NSImage(systemSymbolName: drive.symbol, accessibilityDescription: nil)
    let color = prefs.presentation == .gauges
    if color, let original = icon {
      icon = BarArtwork.glyph(.disk, value: nil, fallback: original)
    }
    let prefix = icon == nil ? String(drive.name.prefix(8)) + " " : ""
    return render(prefix: prefix, value: report?.degrees ?? "—", symbol: icon, mode: prefs.width,
      reference: prefix + "100°C", reserve: 0, color: color)
  }

  private func updateDrives() {
    let visible = prefs.barDrives.filter { drives.report($0.id) != nil }
    for (id, item) in driveItems where !visible.contains(where: { $0.id == id }) {
      driveObservations[id] = nil
      NSStatusBar.system.removeStatusItem(item)
      driveItems[id] = nil
    }
    for drive in visible {
      let id = drive.id
      if driveItems[id] == nil {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "DeskPilot.Drive." + id
        item.behavior = [.removalAllowed]
        item.isVisible = true
        item.button?.target = self
        item.button?.action = #selector(driveClicked(_:))
        driveItems[id] = item
        driveObservations[id] = item.observe(\.isVisible, options: [.new]) { [weak self] item, _ in
          DispatchQueue.main.async { [weak self, weak item] in
            guard let self, let item, !item.isVisible, self.driveItems[id] === item,
              let index = self.model?.barPrefs.drives.firstIndex(where: { $0.id == id }) else { return }
            self.model?.barPrefs.drives[index].inBar = false
          }
        }
      }
      guard let button = driveItems[id]?.button, let report = drives.report(id) else { continue }
      Self.display(Self.driveImage(drive, report: report, prefs: prefs), on: button, mode: prefs.width)
      let label = drive.name + " · " + report.degrees
      button.toolTip = label
      button.setAccessibilityLabel(label)
    }
  }

  @objc private func driveClicked(_ sender: NSStatusBarButton) {
    close()
    model?.openMetric(sender, [.disk])
  }

  private func reconcileBatteries() {
    let visible = Set(prefs.barDevices.map(\.id))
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
            self.prefs.barDevices.contains(where: { $0.id == id }) else { return }
          self.model?.barPrefs.setBatteryMenu(id, false)
        }
      }
    }
  }
  private func updateBatteries() {
    for device in prefs.barDevices {
      guard let button = batteryItems[device.id]?.button else { continue }
      let report = batteries.reports.first { $0.id == device.id }
      let image = Self.batteryImage(device, level: report?.level, mode: prefs.width, style: prefs.presentation)
      Self.display(image, on: button, mode: prefs.width)
      let label = device.name + " · " + (report?.label ?? L("未连接"))
      button.toolTip = label
      button.setAccessibilityLabel(label)
    }
  }
  @objc private func batteryClicked(_ sender: NSStatusBarButton) {
    guard let device = prefs.barDevices.first(where: { batteryItems[$0.id]?.button === sender }) else { return }
    close()
    batteries.refresh()
    let panel = NSPopover()
    panel.behavior = .transient
    panel.contentViewController = NSHostingController(
      rootView: BatteryDetail(monitor: batteries, device: device) { [weak self] in
        self?.close()
        self?.model?.show(.status)
      })
    panel.delegate = self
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
      Self.display(image, on: button, mode: prefs.width)
      let label = group.map { $0.title + " " + $0.value(history.readings[$0]?.value) }.joined(
        separator: "，")
      button.setAccessibilityLabel(label)
      button.toolTip = label
    }
  }
  func close() {
    pop?.performClose(nil)
    pop = nil
  }
  @objc private func clicked(_ sender: NSStatusBarButton) {
    guard let group = prefs.groups.first(where: { items[Self.key($0)]?.button === sender }) else {
      return
    }
    close()
    model?.openMetric(sender, group)
  }
}

extension StatusController: NSPopoverDelegate {
  func popoverDidClose(_ notification: Notification) {
    guard let panel = notification.object as? NSPopover, panel === pop else { return }
    pop = nil
  }
}
