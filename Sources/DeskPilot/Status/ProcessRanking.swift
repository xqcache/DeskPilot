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
  let cpu: Bool
  let interval: Int
  var preview = false
  @State private var rows: [RankedProcess]?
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
        Text(cpu ? "高占用进程" : "常驻内存").fontWeight(.semibold)
        Spacer()
        if let rows, rows.count > 5 {
          Button(expanded ? "收起" : "全部 \(rows.count) 项") { expanded.toggle() }
            .buttonStyle(.plain).foregroundStyle(.tint).font(.caption)
        }
      }
      // Five 23 pt rows, including four 9 pt gaps, even before ps returns.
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
            DashboardBar(value: row.value / first.value * 100, tint: cpu ? Metric.cpu.tint : Metric.memory.tint)
              .frame(width: 56)
            Text(
              cpu
                ? String(format: "%.1f%%", row.value) : String(format: "%.0f MB", row.value / 1024)
            )
            .monospacedDigit().font(.system(size: 12, weight: .medium)).frame(width: 60, alignment: .trailing)
          }.frame(height: 23).font(.system(size: 13)).help("\(row.name) · PID \(row.id)")
        }

      } else {
        Text(rows == nil ? "正在读取…" : "暂无进程数据").foregroundStyle(.secondary)
      }
      }.frame(maxWidth: .infinity, minHeight: 151, alignment: .top)
    }.dashboardCard().help(cpu ? "进程占用按单核 100% 计算" : "常驻内存")
      .task(id: cpu) {
        if preview {
          rows = RankedProcess.parse("1 160.5 Terminal\n2 115.6 Safari\n3 42.7 Xcode\n4 32.4 WindowServer\n5 2.1 DeskPilot\n6 1.2 Finder")
          return
        }
        let useCPU = cpu
        while !Task.isCancelled {
          let snapshot = await Task.detached(priority: .utility) {
            RankedProcess.sample(cpu: useCPU)
          }.value
          guard !Task.isCancelled else { return }
          var next: [Int: NSImage] = [:]
          for row in snapshot {
            let known = rows?.contains { $0.id == row.id && $0.name == row.name } == true
            next[row.id] = (known ? icons[row.id] : nil) ?? icon(for: row)
          }
          icons = next
          rows = snapshot
          try? await Task.sleep(for: .seconds(max(3, interval)))
        }
      }
  }
}
