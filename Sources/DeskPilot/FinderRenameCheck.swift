import AppKit

extension FinderRename {
  @MainActor static func check() async throws {
    guard AXIsProcessTrusted() else { throw Issue("需要允许辅助功能。") }
    let name = "DeskPilot-Rename-" + UUID().uuidString.prefix(8)
    let dir = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appending(
      path: name, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(
      at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let entry = MenuEntry(name: "创建 TXT", ext: "txt", base: "卷宗.草稿🌱")
    let original = try entry.create(in: dir)
    let file = try entry.create(in: dir)
    await withCheckedContinuation { continuation in
      FinderReveal.show([file], app: Bundle.main.bundleURL) { continuation.resume() }
    }
    try await verify(file, expected: "卷宗.草稿🌱 2")
    // Only clean up the two empty files created by this fixture.
    for url in [original, file] {
      if (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) == 0 {
        try? FileManager.default.removeItem(at: url)
      }
    }
    _ = rmdir(dir.path)
  }
  @MainActor private static func verify(_ file: URL, expected: String) async throws {
    guard
      let finder = NSRunningApplication.runningApplications(
        withBundleIdentifier: "com.apple.finder"
      ).first
    else { throw Issue("Finder 未运行") }
    let app = AXUIElementCreateApplication(finder.processIdentifier)
    let dir = file.deletingLastPathComponent()
    for _ in 0..<70 {
      try await Task.sleep(for: .milliseconds(55))
      guard finder.isActive, let field = Accessibility.child(app, kAXFocusedUIElementAttribute)
      else { continue }
      guard
        Accessibility.role(field) == kAXTextFieldRole
          || Accessibility.role(field) == kAXTextAreaRole,
        let text = Accessibility.value(field, kAXValueAttribute) as? String,
        text == file.lastPathComponent || text == expected,
        Accessibility.value(field, kAXSelectedTextAttribute) as? String == expected,
        let raw = Accessibility.value(field, kAXSelectedTextRangeAttribute),
        CFGetTypeID(raw) == AXValueGetTypeID()
      else { continue }
      var range = CFRange()
      guard AXValueGetValue(raw as! AXValue, .cfRange, &range), range.location == 0,
        range.length == expected.utf16.count
      else { continue }
      print("PASS", text, "→", expected, range)
      if let win = Accessibility.children(app, kAXWindowsAttribute).first(where: {
        Accessibility.value($0, kAXTitleAttribute) as? String == dir.lastPathComponent
      }),
        let close = Accessibility.child(win, kAXCloseButtonAttribute)
      {
        AXUIElementPerformAction(close, kAXPressAction as CFString)
      }
      return
    }
    throw Issue("未识别到正确的文件名选区。")
  }
}
