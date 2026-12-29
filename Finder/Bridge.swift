import Foundation

@objc(DeskPilotBridge) protocol Bridge {
  func request(_ data: Data, reply: @escaping (Data) -> Void)
}
let serviceID = "local.xqliang.DeskPilot.Menu.Launcher"
struct Request: Codable {
  var paths: [String]
  var background: Bool
  var action: UUID?
  // Menu discovery needs only the type of selection. Real actions always
  // reclassify and validate their paths in the service.
  var scene: String?
  var warmup: Bool?
  var retryDirectories: [String]?
}
struct Choice: Codable {
  var id: UUID
  var name: String
  var icon: String
  var children: [Choice]
  var iconPNG: Data?
  var iconBackground: SymbolBackground?
  var fileType: String?
}
struct Response: Codable {
  var choices: [Choice] = []
  var failure: String?
  var retryDirectories: [String]?
}
