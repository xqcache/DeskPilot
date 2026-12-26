import SwiftUI

// Shared only by detail views during one dashboard session. No background sampling.
final class RecentRanking<Value> {
  private var sample: Value?
  private var timestamp: TimeInterval = 0

  func store(_ value: Value?, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
    sample = value
    timestamp = now
  }

  func latest(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Value? {
    (0...5).contains(now - timestamp) ? sample : nil
  }
}

struct RankedProcess: Identifiable, Sendable {
  let id: Int
  let name: String
  let value: Double

  static func parse(_ text: String) -> [Self] {
    let rows = text.split(whereSeparator: \.isNewline).compactMap { line -> Self? in
      let fields = line.split(maxSplits: 2, whereSeparator: \.isWhitespace)
      guard fields.count == 3, let pid = Int(fields[0]), pid > 0, pid <= Int(Int32.max),
        let value = Double(fields[1]), value.isFinite, value > 0
      else { return nil }
      let name = (String(fields[2]) as NSString).lastPathComponent
      return Self(id: pid, name: name, value: value)
    }
    return Array(rows.sorted { $0.value > $1.value }.prefix(10))
  }

  // Request executable names only. Never read arguments, save output or run a shell.
  static func sample(cpu: Bool) -> [Self] {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/ps")
    process.arguments = ["-A", "-ww", "-o", cpu ? "pid=,pcpu=,comm=" : "pid=,rss=,comm="]
    process.environment = ["LC_ALL": "C"]
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return [] }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { return [] }
    return parse(String(decoding: data, as: UTF8.self)).filter {
      $0.id != Int(process.processIdentifier)
    }
  }
}

// NSSegmentedControl cannot be sampled by the dashboard's Metal layer effect.
// Keep both the labels and selection in SwiftUI's drawing pass.
struct NetworkDirectionPicker: View {
  let active: Metric
  let select: (Metric) -> Void

  var body: some View {
    HStack(spacing: 2) {
      ForEach([Metric.download, .upload], id: \.self) { key in
        let selected = active == key
        Button { select(key) } label: {
          Text(key == .download ? "下载" : "上传")
            .font(.system(size: 11, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.primary : Color.dashboardNote)
            .frame(width: 53, height: 19)
            .background(Color.primary.opacity(selected ? 0.14 : 0), in: Capsule())
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
      }
    }.padding(2).background(Color.primary.opacity(0.07), in: Capsule())
      .accessibilityElement(children: .contain).accessibilityLabel("排行方向")
  }
}

struct ProcessRanking: View {
  let metric: Metric
  let interval: Int
  let recent: RecentRanking<NetworkRanking>
  let recentGPU: RecentRanking<[RankedProcess]>
  var preview = false
  @State private var snapshot: [RankedProcess]?
  @State private var network: NetworkRanking?
  @State private var direction: Metric?
  @State private var unavailable = false
  private var cpu: Bool { metric == .cpu }
  private var active: Metric { direction ?? metric }
  private var rows: [RankedProcess]? {
    guard metric.network else { return snapshot }
    return active == .upload ? network?.upload : network?.download
  }

  private func formatted(_ value: Double) -> String {
    if metric.network { return Metric.speed(value) }
    if metric == .gpu && value < 0.05 { return "<0.1%" }
    return cpu || metric == .gpu ? String(format: "%.1f%%", value) : String(format: "%.0f MB", value / 1024)
  }

  private var hint: String {
    if network?.externalOnly == true { return "连接明细暂不可用，仅统计外网连接。本机代理的流量显示在代理进程下。" }
    if metric.network { return "统计应用直连、隧道和发往本机系统代理的流量。代理转发单独显示，不与应用相加。" }
    if metric == .gpu { return "按驱动上报的各进程 GPU 运行时间估算。任务可并行，进程占比之和可能与总使用率不同。" }
    return cpu ? "进程占用按单核 100% 计算" : "常驻内存"
  }

  private var forwarding: Double {
    guard let network else { return 0 }
    return active == .upload ? network.forwardedUp : network.forwardedDown
  }

  private var emptyText: String {
    if metric == .gpu { return unavailable ? "当前驱动未提供进程 GPU 数据" : "暂无活跃的 GPU 进程" }
    if unavailable { return "暂时无法读取进程网速" }
    if forwarding > 0 { return "仅检测到代理转发，暂未识别来源应用" }
    if metric.network { return active == .upload ? "暂无上传流量" : "暂无下载流量" }
    return "暂无进程数据"
  }

  @State private var expanded = false
  @State private var icons: [Int: NSImage] = [:]

  private func icon(for row: RankedProcess) -> NSImage? {
    let app = NSRunningApplication(processIdentifier: pid_t(row.id))
    if let icon = app?.icon { return icon }
    guard let path = app?.executableURL?.path, let range = path.range(of: ".app/") else { return nil }
    return NSWorkspace.shared.icon(forFile: String(path[..<range.upperBound]))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack {
        Text(metric.network ? "进程网速" : metric == .memory ? "常驻内存" : "高占用进程").fontWeight(.semibold)
        if metric.network {
          NetworkDirectionPicker(active: active) { direction = $0 }
        }
        Spacer()
        if let rows, rows.count > 5 {
          Button(expanded ? "收起" : "全部 \(rows.count) 项") { expanded.toggle() }
            .buttonStyle(DashboardAction()).font(.caption)
        }
      }.frame(minHeight: 23)
      // Five 23 pt rows, including four 9 pt gaps, even before the first sample.
      VStack(spacing: 9) {
      if let rows, let first = rows.first {
        ForEach(Array(rows.prefix(expanded ? 10 : 5))) { row in
          HStack {
            if let icon = icons[row.id] {
              Image(nsImage: icon).resizable().frame(width: 21, height: 21)
            } else {
              Image(systemName: row.name == "WindowServer" ? "macwindow" : "terminal")
                .font(.caption).foregroundStyle(.white).frame(width: 21, height: 21)
                .background(row.name == "WindowServer" ? Color.indigo : Color.gray.opacity(0.5),
                            in: RoundedRectangle(cornerRadius: 6))
            }
            Text(row.name).lineLimit(1).minimumScaleFactor(0.87).truncationMode(.tail)
            Spacer(minLength: 1)
            DashboardBar(value: row.value / first.value * 100, tint: active.tint)
              .frame(width: 56)
            Text(formatted(row.value))
              .monospacedDigit().font(.system(size: 12, weight: .medium))
              .lineLimit(1).minimumScaleFactor(0.8)
              .frame(width: metric.network ? 76 : 60, alignment: .trailing)
          }.frame(height: 23).font(.system(size: 13)).help("\(row.name) · PID \(row.id)")
        }

      } else if rows != nil || unavailable {
        Text(emptyText).foregroundStyle(Color.dashboardNote)
      } else if metric.network {
        // Preserve the row geometry until the first pair of counters arrives.
        ForEach(0..<5, id: \.self) { index in
          HStack {
            RoundedRectangle(cornerRadius: 6).frame(width: 21, height: 21)
            Capsule().frame(width: [90, 118, 78, 104, 86][index], height: 9)
            Spacer()
            Capsule().frame(width: 52, height: 9)
          }.frame(height: 23).foregroundStyle(Color.primary.opacity(0.08)).accessibilityHidden(true)
        }
      }
      }.frame(maxWidth: .infinity, minHeight: 151, alignment: .top)
      if network?.externalOnly == true {
        Text("仅统计外网连接，代理流量计入代理进程").font(.caption).foregroundStyle(Color.dashboardNote)
      } else if let network, network.forwardedDown > 0 || network.forwardedUp > 0 {
        Divider()
        HStack {
          Text("代理转发（单列）")
          Spacer()
          Text(Metric.speed(forwarding)).monospacedDigit()
        }.font(.caption).foregroundStyle(Color.dashboardNote)
      }
    }.dashboardCard().help(hint)
      .task(id: metric) {
        if preview {
          if metric.network {
            network = NetworkRanking(
              download: RankedProcess.parse("1 12400 Safari\n2 5300 Xcode\n3 431 Music\n4 52 Mail\n5 0.3 Finder"),
              upload: RankedProcess.parse("5 6700 Finder\n4 195 Mail\n1 71 Safari\n3 3 Music\n2 0.5 Xcode"))
          } else if metric == .gpu {
            snapshot = RankedProcess.parse("1 12.4 WindowServer\n2 4.7 Safari\n3 2.1 Xcode\n4 1.3 DeskPilot\n5 0.4 Finder\n6 0.1 Music")
          } else {
            snapshot = RankedProcess.parse("1 160.5 Terminal\n2 115.6 Safari\n3 42.7 Xcode\n4 32.4 WindowServer\n5 2.1 DeskPilot\n6 1.2 Finder")
          }
          return
        }
        var baseline: GPUProcessSample?
        if metric.network || metric == .gpu {
          if metric.network { network = recent.latest() }
          else { snapshot = recentGPU.latest() }
          unavailable = false
          for row in displayedProcesses where icons[row.id] == nil {
            icons[row.id] = icon(for: row)
          }
        }
        let useCPU = cpu
        var first = true
        while !Task.isCancelled {
          let previous = displayedProcesses
          if metric.network {
            let result = await NetworkRanking.sample(seconds: first ? 1 : max(1, interval))
            guard !Task.isCancelled else { return }
            recent.store(result)
            network = result
            unavailable = result == nil
            first = false
          } else if metric == .gpu {
            let sample = await Task.detached(priority: .utility) { GPUProcessSample.read() }.value
            guard !Task.isCancelled else { return }
            let prior = baseline
            baseline = sample.nanoseconds.isEmpty ? nil : sample
            if prior == nil && !sample.nanoseconds.isEmpty {
              try? await Task.sleep(for: .milliseconds(350))
              continue
            }
            let result = prior.flatMap { sample.ranking(since: $0) }
            recentGPU.store(result)
            snapshot = result
            unavailable = result == nil
          } else {
            let result = await Task.detached(priority: .utility) {
              RankedProcess.sample(cpu: useCPU)
            }.value
            guard !Task.isCancelled else { return }
            snapshot = result
          }
          var next: [Int: NSImage] = [:]
          for row in displayedProcesses where next[row.id] == nil {
            let known = previous.contains { $0.id == row.id && $0.name == row.name }
            next[row.id] = (known ? icons[row.id] : nil) ?? icon(for: row)
          }
          icons = next
          if metric == .gpu && !unavailable {
            try? await Task.sleep(for: .seconds(max(1, interval)))
          } else if !metric.network || unavailable {
            try? await Task.sleep(for: .seconds(max(3, interval)))
          }
        }
      }
  }

  private var displayedProcesses: [RankedProcess] {
    if let network { return network.download + network.upload }
    return snapshot ?? []
  }
}
