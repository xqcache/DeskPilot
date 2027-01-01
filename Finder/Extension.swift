import AppKit
import FinderSync

@objc(DeskFinder) final class DeskFinder: FIFinderSync {
  private var actions = [Int: Request]()
  private var nextTag = 1
  private var client: NSXPCConnection?
  private var cached: [SceneKind: (date: Date, items: [Choice])] = [:]
  private var volumeObservers: [NSObjectProtocol] = []
  override init() {
    super.init()
    let center = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
      NSWorkspace.didRenameVolumeNotification,
    ] {
      volumeObservers.append(center.addObserver(forName: name, object: nil, queue: .main) {
        [weak self] _ in self?.refreshVolumeRoots()
      })
    }
    refreshVolumeRoots()
    send(Request(paths: [], background: true, warmup: true)) { _ in }
  }
  // Finder tracks individual file-system roots. Watching /Volumes alone does not
  // reliably cover the contents of separately mounted drives. No directory scan
  // or file access is needed; registering roots only controls menu presentation.
  private func refreshVolumeRoots() {
    var roots: Set<URL> = [
      URL(fileURLWithPath: "/", isDirectory: true),
      URL(fileURLWithPath: "/Volumes", isDirectory: true),
    ]
    let volumes = FileManager.default.mountedVolumeURLs(
      includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
    for volume in volumes where volume.isFileURL {
      roots.insert(URL(fileURLWithPath: volume.standardizedFileURL.path, isDirectory: true))
    }
    let controller = FIFinderSyncController.default()
    if controller.directoryURLs != roots { controller.directoryURLs = roots }
  }
  deinit {
    let center = NSWorkspace.shared.notificationCenter
    volumeObservers.forEach { center.removeObserver($0) }
    client?.invalidate()
  }
  // All requests originate on the menu thread. Replies must never wait for
  // that thread as Finder asks for a menu synchronously.
  private func connection() -> NSXPCConnection {
    if let client { return client }
    let value = NSXPCConnection(serviceName: serviceID)
    value.remoteObjectInterface = NSXPCInterface(with: Bridge.self)
    value.invalidationHandler = { [weak self, weak value] in
      DispatchQueue.main.async { [weak self, weak value] in
        guard let self, self.client === value else { return }
        self.client = nil
      }
    }
    value.resume()
    client = value
    return value
  }
  func send(_ req: Request, done: @escaping (Response?) -> Void) {
    let client = connection()
    guard let data = try? JSONEncoder().encode(req),
      let remote = client.remoteObjectProxyWithErrorHandler({ _ in done(nil) }) as? Bridge
    else {
      done(nil)
      return
    }
    remote.request(data) { done(try? JSONDecoder().decode(Response.self, from: $0)) }
  }
  final class ResultBox { var response: Response? }
  override func menu(for kind: FIMenuKind) -> NSMenu? {
    let ctl = FIFinderSyncController.default()
    let bg = kind == .contextualMenuForContainer
    guard bg || kind == .contextualMenuForItems else { return nil }
    let urls = bg ? [ctl.targetedURL()].compactMap { $0 } : ctl.selectedItemURLs() ?? []
    guard !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return nil }
    let scene = SceneKind.classify(urls, background: bg)
    let req = Request(paths: urls.map(\.path), background: bg)
    let lock = DispatchSemaphore(value: 0)
    let box = ResultBox()
    send(Request(paths: [], background: bg, scene: scene.rawValue)) {
      box.response = $0
      lock.signal()
    }
    let items: [Choice]
    if lock.wait(timeout: .now() + 0.25) == .success, let reply = box.response {
      guard reply.failure == nil else {
        cached.removeValue(forKey: scene)
        return unavailable(L("无法读取菜单配置"))
      }
      cached[scene] = (Date(), reply.choices)
      items = reply.choices
    } else if let last = cached[scene], Date().timeIntervalSince(last.date) < 15 {
      // Only menu presentation is cached. Actions always revalidate the live config.
      items = last.items
    } else {
      return unavailable(L("菜单服务未响应，请重试"))
    }
    actions.removeAll(keepingCapacity: true)
    return items.isEmpty ? nil : build(items, req)
  }
  private func unavailable(_ reason: String) -> NSMenu {
    let menu = NSMenu()
    menu.addItem(withTitle: "DeskPilot · " + reason, action: nil, keyEquivalent: "").isEnabled =
      false
    return menu
  }
  func build(_ items: [Choice], _ req: Request) -> NSMenu {
    let menu = NSMenu()
    let appearance = NSApp?.effectiveAppearance ?? NSAppearance.currentDrawing()
    let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    for item in items {
      let row = NSMenuItem(title: item.name, action: nil, keyEquivalent: "")
      if let type = item.fileType, let icon = FileMenuIcon(rawValue: type) {
        row.image = icon.image(size: 16, dark: dark)
      } else {
        row.image = MenuIcon.render(
          symbol: item.icon, png: item.iconPNG, background: item.iconBackground)
      }
      if item.children.isEmpty {
        var request = req
        request.action = item.id
        row.target = self
        row.action = #selector(performAction(_:))
        row.tag = nextTag
        actions[nextTag] = request
        nextTag &+= 1
      } else {
        row.submenu = build(item.children, req)
      }
      menu.addItem(row)
    }
    return menu
  }
  @objc func performAction(_ sender: NSMenuItem) {
    guard let request = actions[sender.tag] else { return }
    perform(request)
  }
  private func perform(_ request: Request) {
    send(request) { [weak self] response in
      guard let response else { DispatchQueue.main.async { NSSound.beep() }; return }
      guard let failure = response.failure else { return }
      DispatchQueue.main.async {
        let alert = NSAlert()
        alert.messageText = "DeskPilot"
        alert.informativeText = failure
        guard let directories = response.retryDirectories, !directories.isEmpty else {
          alert.addButton(withTitle: L("好"))
          alert.runModal()
          return
        }
        alert.addButton(withTitle: L("仅重试失败目录"))
        alert.addButton(withTitle: L("取消"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        var retry = request
        retry.retryDirectories = directories
        self?.perform(retry)
      }
    }
  }
}
