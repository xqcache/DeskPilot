import AppKit

struct TaskSpec {
  var executable: String
  var arguments: [String]
  var directory = NSHomeDirectory()
  var input: String? = nil
  static func apple(_ source: String, args: [String] = []) -> TaskSpec {
    TaskSpec(executable: "/usr/bin/osascript", arguments: ["-"] + args, input: source)
  }
  static func shell(_ rule: Rule, paths: [String] = []) -> TaskSpec {
    let path = rule.directory.expanded
    let content =
      rule.fromFile ? "exec \(rule.shell.quoted) \(rule.file.expanded.quoted) \"$@\"" : rule.script
    let command = "cd -- \(path.quoted) || exit 1\n" + content
    let flags =
      rule.startup
      ? (rule.shell == "/bin/zsh" ? "-lic" : "-lc") : (rule.shell == "/bin/zsh" ? "-fc" : "-c")
    let argv = [flags, command, "DeskPilot"] + paths
    if rule.terminal {
      let line = ([rule.shell] + argv).map(\.quoted).joined(separator: " ")
      return .apple(
        """
        on run argv
            tell application "Terminal"
                do script (item 1 of argv)
                activate
            end tell
        end run
        """, args: [line])
    }
    return TaskSpec(executable: rule.shell, arguments: argv, directory: path)
  }
  static func forRule(_ rule: Rule, paths: [String] = []) -> TaskSpec {
    switch rule.kind {
    case .builtin: preconditionFailure("Internal actions do not spawn a process")
    case .shell: return .shell(rule, paths: paths)
    case .appleScript:
      if rule.fromFile {
        return TaskSpec(executable: "/usr/bin/osascript", arguments: [rule.file.expanded] + paths)
      }
      return .apple(rule.script, args: paths)
    case .app:
      if rule.isFinder {
        return .apple(
          """
          tell application "Finder"
              make new Finder window
              activate
          end tell
          """)
      }
      if rule.isTerminal {
        return .apple(
          """
          tell application "Terminal"
              do script ""
              activate
          end tell
          """)
      }
      return .apple(rule.customWindow)
    }
  }
}

// Drain both pipes concurrently, even when the retained preview is full.
private final class Preview: @unchecked Sendable {
  private(set) var data = Data()
  private(set) var truncated = false
  func drain(_ stream: FileHandle, capture: Bool) {
    while let block = try? stream.read(upToCount: 8192), !block.isEmpty {
      guard capture else { continue }
      let available = 65536 - data.count
      data.append(block.prefix(available))
      if block.count > available { truncated = true }
    }
  }
  var text: String {
    String(decoding: data, as: UTF8.self).trimmed + (truncated ? L("\n… 输出已截断") : "")
  }
}

final class Job: @unchecked Sendable {
  private let process = Process()
  private let lock = NSLock()
  private var stopped = false
  private var cancelled: Bool {
    lock.lock()
    defer { lock.unlock() }
    return stopped
  }

  func stop() {
    lock.lock()
    stopped = true
    lock.unlock()
    if process.isRunning {
      process.terminate()
      DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [self] in
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
      }
    }
  }
  func run(_ spec: TaskSpec, capture: Bool, done: @escaping (Bool, String) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async { [self] in
      let out = Pipe()
      let err = Pipe()
      let input = Pipe()
      process.executableURL = URL(fileURLWithPath: spec.executable)
      process.arguments = spec.arguments
      process.currentDirectoryURL = URL(fileURLWithPath: spec.directory)
      process.standardInput = spec.input == nil ? FileHandle.nullDevice : input.fileHandleForReading
      process.standardOutput = out
      process.standardError = err
      let result: (Bool, String)
      do {
        try process.run()
        if cancelled { process.terminate() }
        let stdout = Preview()
        let stderr = Preview()
        let group = DispatchGroup()
        for (buf, pipe) in [(stdout, out), (stderr, err)] {
          DispatchQueue.global().async(group: group) {
            buf.drain(pipe.fileHandleForReading, capture: capture)
          }
        }
        if let source = spec.input {
          try? input.fileHandleForWriting.write(contentsOf: Data(source.utf8))
          try? input.fileHandleForWriting.close()
        }
        process.waitUntilExit()
        group.wait()
        let status = process.terminationStatus
        let headline = cancelled ? L("已停止") : L("退出码 \(status)")
        result = (
          !cancelled && status == 0,
          [headline, stdout.text, stderr.text].filter { !$0.isEmpty }.joined(separator: "\n")
        )
      } catch { result = (false, error.localizedDescription) }
      DispatchQueue.main.async { done(result.0, result.1) }
    }
  }
}

final class Runner: ObservableObject {
  @Published var jobs: [UUID: Job] = [:]
  @Published var output = ""
  @Published var failure = ""
  var internalAction: ((Builtin) -> String?)?
  private var testID: UUID?
  func clearTest() {
    testID = nil
    output = ""
  }
  func stop(_ id: UUID) { jobs[id]?.stop() }
  func perform(_ rule: Rule, test: Bool = false) {
    guard jobs[rule.id] == nil else { return }
    failure = ""
    if test {
      testID = rule.id
      output = L("正在运行…")
    }
    let finish: (Bool, String) -> Void = { [weak self] ok, text in
      guard let self else { return }
      self.jobs.removeValue(forKey: rule.id)
      if test && self.testID == rule.id { self.output = text }
      if !ok && !test && text != L("已停止") {
        self.failure = L("\(rule.name) 执行失败。请在设置中测试并检查自动化权限。")
      }
    }
    if let problem = rule.problem {
      finish(false, problem)
      return
    }
    if rule.kind == .builtin {
      let error = internalAction?(rule.builtin ?? .pin)
      finish(error == nil, error ?? L("已执行"))
      return
    }
    if rule.kind == .app {
      guard let url = rule.appURL else {
        finish(false, L("找不到应用，请重新选择。"))
        return
      }
      let running = NSRunningApplication.runningApplications(withBundleIdentifier: rule.appID).first
      if rule.behavior == .toggle, let running, running.isActive {
        let ok = running.hide()
        finish(ok, ok ? L("已隐藏") : L("无法隐藏应用"))
        return
      }
      if rule.behavior != .newWindow {
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { app, error in
          DispatchQueue.main.async { finish(app != nil, error?.localizedDescription ?? L("已打开应用")) }
        }
        return
      }
      if rule.isTerminal {
        // Opening a directory works on cold launch without a second default window.
        NSWorkspace.shared.open(
          [FileManager.default.homeDirectoryForCurrentUser], withApplicationAt: url,
          configuration: .init()
        ) { app, error in
          DispatchQueue.main.async { finish(app != nil, error?.localizedDescription ?? L("已请求新终端窗口")) }
        }
        return
      }
    }
    let job = Job()
    jobs[rule.id] = job
    job.run(.forRule(rule), capture: test, done: finish)
  }
}
