import AppKit
import Security

@main final class Service: NSObject, NSXPCListenerDelegate, Bridge {
  static let server = Service()
  private let diagnostics = DispatchQueue(label: "DeskPilot.Finder.receipts", qos: .utility)
  private func report(menu: Bool, failed: Bool) {
    diagnostics.async { FinderReceipt.report(menu: menu, failed: failed) }
  }
  static func main() {
    let listener = NSXPCListener.service()
    listener.delegate = server
    listener.resume()
  }
  // Pin the peer to the signed Finder extension that contains this service.
  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection)
    -> Bool
  {
    guard connection.effectiveUserIdentifier == geteuid() else { return false }
    let appex = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    var code: SecStaticCode?
    var info: CFDictionary?
    guard appex.pathExtension == "appex",
      SecStaticCodeCreateWithPath(appex as CFURL, [], &code) == errSecSuccess, let code,
      SecCodeCopySigningInformation(code, [], &info) == errSecSuccess,
      let hash = (info as NSDictionary?)?[kSecCodeInfoUnique] as? Data
    else { return false }
    connection.setCodeSigningRequirement(
      "cdhash H\"" + hash.map { String(format: "%02x", $0) }.joined() + "\"")
    connection.exportedInterface = NSXPCInterface(with: Bridge.self)
    connection.exportedObject = self
    connection.resume()
    return true
  }
  func request(_ data: Data, reply: @escaping (Data) -> Void) {
    AppLanguage.refresh()
    let finish: (Response) -> Void = { reply((try? JSONEncoder().encode($0)) ?? Data()) }
    var discovery = false
    var warmup = false
    do {
      let req = try JSONDecoder().decode(Request.self, from: data)
      discovery = req.action == nil
      warmup = discovery && req.warmup == true
      let probe = AppLanguage.isMenuProbe
      if probe && !discovery { throw Issue(L("该菜单已停用。")) }
      if !probe && FinderPause.active() {
        finish(Response(failure: discovery ? nil : L("已暂停")))
        return
      }
      let tree = try probe ? MenuTree() : MenuTree.load()
      if warmup {
        finish(Response())
        report(menu: false, failed: false)
        return
      }
      let scene: SceneKind
      if discovery, let key = req.scene, let kind = SceneKind(rawValue: key) {
        scene = kind
      } else {
        let urls = try MenuEntry.targets(req.paths, dirs: false)
        scene = SceneKind.classify(urls, background: req.background)
      }
      guard let id = req.action else {
        func choices(_ parent: UUID?) -> [Choice] {
          tree.children(parent, scene).map {
            Choice(
              id: $0.id, name: $0.displayName, icon: $0.icon, children: $0.group ? choices($0.id) : [],
              iconPNG: $0.iconPNG, iconBackground: $0.customIcon?.background, fileType: $0.fileIcon?.rawValue)
          }
        }
        finish(Response(choices: choices(nil)))
        report(menu: true, failed: false)
        return
      }
      guard let item = tree.visible(scene).first(where: { $0.id == id }) else {
        throw Issue(L("该菜单已停用。"))
      }
      try item.validate(tree.entries)
      let targets = try MenuEntry.targets(req.paths, dirs: item.directories || item.ext != nil)
      if req.retryDirectories != nil, item.ext == nil { throw Issue(L("该菜单已停用。")) }
      if item.action == .copyPath {
        try MenuEntry.copyPaths(targets, to: .general)
        finish(Response())
        return
      }
      if item.ext != nil {
        let result = try item.createFiles(in: targets, retry: req.retryDirectories)
        let response = Response(failure: result.message,
          retryDirectories: result.failed.isEmpty ? nil : result.failed.map(\.path))
        guard !result.files.isEmpty else { finish(response); return }
        let app = result.failed.isEmpty ? FinderReceipt.containingApp : nil
        FinderReveal.show(result.files, app: app) { finish(response) }
        return
      }
      var rule = item.rule
      if rule.kind == .app {
        guard let url = rule.appURL else { throw Issue(L("找不到应用。")) }
        NSWorkspace.shared.open(targets, withApplicationAt: url, configuration: .init()) {
          _, error in finish(Response(failure: error?.localizedDescription))
        }
      } else {
        if item.follow { rule.directory = try MenuEntry.targets(req.paths, dirs: true)[0].path }
        Job().run(.forRule(rule, paths: targets.map(\.path)), capture: false) { ok, msg in
          finish(Response(failure: ok ? nil : msg))
        }
      }
    } catch {
      finish(Response(failure: error.localizedDescription))
      if discovery { report(menu: !warmup, failed: true) }
    }
  }
}
