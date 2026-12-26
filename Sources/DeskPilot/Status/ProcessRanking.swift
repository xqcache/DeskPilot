import SwiftUI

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

struct ProcessRanking: View {
  let metric: Metric
  let interval: Int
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
    return cpu ? String(format: "%.1f%%", value) : String(format: "%.0f MB", value / 1024)
  }

  private var hint: String {
    if metric.network { return "统计应用直连、隧道和发往本机系统代理的流量。代理转发单独显示，不与应用相加。" }
    return cpu ? "进程占用按单核 100% 计算" : "常驻内存"
  }

  private var forwarding: Double {
    guard let network else { return 0 }
    return active == .upload ? network.forwardedUp : network.forwardedDown
  }

  private var emptyText: String {
    if unavailable { return "暂时无法读取进程网速" }
    if rows == nil { return "正在读取…" }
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
        Text(metric.network ? "进程网速" : cpu ? "高占用进程" : "常驻内存").fontWeight(.semibold)
        if metric.network {
          Picker("排行方向", selection: Binding(get: { active }, set: { direction = $0 })) {
            Text("下载").tag(Metric.download)
            Text("上传").tag(Metric.upload)
          }.labelsHidden().pickerStyle(.segmented).controlSize(.small).frame(width: 112)
        }
        Spacer()
        if let rows, rows.count > 5 {
          Button(expanded ? "收起" : "全部 \(rows.count) 项") { expanded.toggle() }
            .buttonStyle(.plain).foregroundStyle(.tint).font(.caption)
        }
      }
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

      } else {
        Text(emptyText).foregroundStyle(.secondary)
      }
      }.frame(maxWidth: .infinity, minHeight: 151, alignment: .top)
      if let network, network.forwardedDown > 0 || network.forwardedUp > 0 {
        Divider()
        HStack {
          Text("代理转发（单列）")
          Spacer()
          Text(Metric.speed(forwarding)).monospacedDigit()
        }.font(.caption).foregroundStyle(.secondary)
      }
    }.dashboardCard().help(hint)
      .task(id: metric) {
        if preview {
          if metric.network {
            network = NetworkRanking(
              download: RankedProcess.parse("1 12400 Safari\n2 5300 Xcode\n3 431 Music\n4 52 Mail\n5 0.3 Finder"),
              upload: RankedProcess.parse("5 6700 Finder\n4 195 Mail\n1 71 Safari\n3 3 Music\n2 0.5 Xcode"))
          } else {
            snapshot = RankedProcess.parse("1 160.5 Terminal\n2 115.6 Safari\n3 42.7 Xcode\n4 32.4 WindowServer\n5 2.1 DeskPilot\n6 1.2 Finder")
          }
          return
        }
        let useCPU = cpu
        var first = true
        while !Task.isCancelled {
          let previous = displayedProcesses
          if metric.network {
            let result = await NetworkRanking.sample(seconds: first ? 1 : max(1, interval))
            guard !Task.isCancelled else { return }
            network = result
            unavailable = result == nil
            first = false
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
          if !metric.network || unavailable {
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
