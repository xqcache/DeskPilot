import AppKit

enum FinderReveal {
  static let command = "--rename-created"
  private static let pathKey = "DESKPILOT_CREATED_FILE"

  static func show(_ files: [URL], app: URL?, completion: @escaping () -> Void) {
    // The Accessibility grant belongs to DeskPilot, not Finder Sync or Launcher.
    // A short-lived background launch also works if the menu bar app was quit.
    guard files.count == 1, let file = files.first, let app else {
      NSWorkspace.shared.activateFileViewerSelecting(files)
      completion()
      return
    }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = false
    config.createsNewApplicationInstance = true
    config.addsToRecentItems = false
    config.arguments = [command]
    config.environment = [pathKey: file.path]
    NSWorkspace.shared.openApplication(at: app, configuration: config) { instance, _ in
      if instance == nil { NSWorkspace.shared.activateFileViewerSelecting(files) }
      completion()
    }
  }

  static func requestedFile(_ environment: [String: String] = ProcessInfo.processInfo.environment)
    -> URL?
  {
    guard let path = environment[pathKey], path.hasPrefix("/") else { return nil }
    let url = URL(fileURLWithPath: path, isDirectory: false)
    guard MenuEntry.formats.contains(url.pathExtension),
      let info = try? url.resourceValues(forKeys: [
        .creationDateKey, .isRegularFileKey, .isSymbolicLinkKey,
      ]),
      info.isRegularFile == true, info.isSymbolicLink != true,
      let date = info.creationDate, abs(date.timeIntervalSinceNow) < 5
    else { return nil }
    return url
  }
}
