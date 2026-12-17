import AppKit
import ApplicationServices

enum FinderRename {
  static func value(_ node: AXUIElement, _ name: String) -> CFTypeRef? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, name as CFString, &result) == .success else {
      return nil
    }
    return result
  }
  static func child(_ node: AXUIElement, _ name: String) -> AXUIElement? {
    guard let result = value(node, name), CFGetTypeID(result) == AXUIElementGetTypeID() else {
      return nil
    }
    return (result as! AXUIElement)
  }
  static func children(_ node: AXUIElement, _ name: String = kAXChildrenAttribute) -> [AXUIElement]
  {
    value(node, name) as? [AXUIElement] ?? []
  }
  static func role(_ node: AXUIElement) -> String {
    value(node, kAXRoleAttribute) as? String ?? ""
  }

  // List view exposes selected rows, while icon, column and gallery views expose
  // selected groups. Limit traversal to the one selected item and its cells.
  private static func selectedURL(in focus: AXUIElement) -> URL? {
    let selected: [AXUIElement]
    switch role(focus) {
    case kAXOutlineRole, kAXTableRole: selected = children(focus, kAXSelectedRowsAttribute)
    case kAXListRole: selected = children(focus, kAXSelectedChildrenAttribute)
    default: return nil
    }
    guard selected.count == 1, let item = selected.first else { return nil }
    for node in [item] + children(item) {
      if let url = value(node, kAXURLAttribute) as? URL { return url }
      if role(node) == kAXCellRole {
        for element in children(node) {
          if let url = value(element, kAXURLAttribute) as? URL { return url }
        }
      }
    }
    return nil
  }

  private static func selected(_ file: URL, in app: AXUIElement) -> Bool {
    guard let focus = child(app, kAXFocusedUIElementAttribute),
      let selected = selectedURL(in: focus), selected.isFileURL
    else { return false }
    return selected.path == file.path
      || (selected.lastPathComponent == file.lastPathComponent
        && selected.deletingLastPathComponent().resolvingSymlinksInPath().path
          == file.deletingLastPathComponent().resolvingSymlinksInPath().path)
  }

  private static func renameCommand(_ app: AXUIElement, finder: NSRunningApplication)
    -> AXUIElement?
  {
    guard let bar = child(app, kAXMenuBarAttribute) else { return nil }
    let title =
      finder.bundleURL.flatMap { Bundle(url: $0) }?.localizedString(
        forKey: "OPI-Bm-bCw.title", value: "Rename", table: "MenuBar") ?? "Rename"
    // Apple, Finder, File. Never click an item by position.
    if let menu = children(bar).dropFirst(2).first {
      for list in children(menu) {
        for entry in children(list) where value(entry, kAXTitleAttribute) as? String == title {
          if value(entry, kAXEnabledAttribute) as? Bool == true { return entry }
        }
      }
    }
    return nil
  }

  // Finder may hide the extension. Use the editor's Unicode representation
  // for the UTF-16 range, including any duplicate-name suffix added at creation.
  static func nameRange(file: URL, text: String) -> CFRange? {
    let stem = file.deletingPathExtension().lastPathComponent
    guard !stem.isEmpty else { return nil }
    if text == stem { return CFRange(location: 0, length: text.utf16.count) }
    guard text == file.lastPathComponent, let dot = text.lastIndex(of: ".") else { return nil }
    return CFRange(location: 0, length: text[..<dot].utf16.count)
  }

  @MainActor static func begin(_ file: URL) async {
    // Finder may restore the old selection as its context menu closes.
    // Reveal from the app, not the Finder-hosted service, then wait for the exact file.
    try? await Task.sleep(for: .milliseconds(130))
    NSWorkspace.shared.activateFileViewerSelecting([file])
    guard AXIsProcessTrusted(),
      let finder = NSRunningApplication.runningApplications(
        withBundleIdentifier: "com.apple.finder"
      ).first
    else { return }
    let app = AXUIElementCreateApplication(finder.processIdentifier)
    AXUIElementSetMessagingTimeout(app, 0.3)
    let deadline = ContinuousClock.now + .seconds(2)
    var wasActive = false
    while ContinuousClock.now < deadline && !Task.isCancelled {
      if finder.isActive {
        wasActive = true
        if selected(file, in: app), let command = renameCommand(app, finder: finder) {
          guard selected(file, in: app), finder.isActive,
            AXUIElementPerformAction(command, kAXPressAction as CFString) == .success
          else { return }
          await selectStem(file, app: app, finder: finder)
          return
        }
      } else if wasActive {
        return
      }
      try? await Task.sleep(for: .milliseconds(50))
    }
  }

  @MainActor private static func selectStem(
    _ file: URL, app: AXUIElement, finder: NSRunningApplication
  ) async {
    // Finder normally selects the stem itself. Only adjust a full-name
    // selection in its inline editor, never overwrite a user's edits or caret.
    for _ in 0..<12 {
      try? await Task.sleep(for: .milliseconds(30))
      guard finder.isActive, !Task.isCancelled else { return }
      guard let field = child(app, kAXFocusedUIElementAttribute),
        role(field) == kAXTextFieldRole || role(field) == kAXTextAreaRole
      else { continue }
      guard let text = value(field, kAXValueAttribute) as? String,
        var range = nameRange(file: file, text: text),
        range.length < text.utf16.count,
        value(field, kAXSelectedTextAttribute) as? String == text,
        let selection = AXValueCreate(.cfRange, &range)
      else { return }
      AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, selection)
      return
    }
  }
}
