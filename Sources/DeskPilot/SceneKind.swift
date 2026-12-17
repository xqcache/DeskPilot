import Foundation

enum SceneKind: String, Codable, CaseIterable {
  case background = "空白处"
  case folder = "文件夹"
  case file = "文件"
  case multiple = "多选"
  static func classify(_ urls: [URL], background: Bool) -> Self {
    if background { return .background }
    if urls.count > 1 { return .multiple }
    return urls.first?.hasDirectoryPath == true ? .folder : .file
  }
}
