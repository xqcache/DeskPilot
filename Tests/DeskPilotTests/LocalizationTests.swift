import XCTest
@testable import DeskPilot

final class LocalizationTests: XCTestCase {
  func testLanguageFallbacksAndOverrides() {
    XCTAssertEqual(AppLanguage.system.resolved(preferred: ["zh-Hant-TW", "en-US"]), .chinese)
    XCTAssertEqual(AppLanguage.system.resolved(preferred: ["zh_CN"]), .chinese)
    XCTAssertEqual(AppLanguage.system.resolved(preferred: ["de", "en-GB", "zh"]), .english)
    XCTAssertEqual(AppLanguage.system.resolved(preferred: ["ja"]), .english)
    XCTAssertEqual(AppLanguage.system.resolved(preferred: []), .english)
    XCTAssertEqual(AppLanguage.english.resolved(preferred: ["zh"]), .english)
    XCTAssertEqual(AppLanguage.chinese.resolved(preferred: ["en"]), .chinese)
  }

  func testInterpolationPreservesUserValues() {
    let name = "文档 {1} 100% %@"
    let text: InterfaceString = "已选 \(8) 类\(name)文件"
    XCTAssertEqual(text.key, "已选 {0} 类{1}文件")
    XCTAssertEqual(text.render(text.key), "已选 8 类文档 {1} 100% %@文件")
    XCTAssertEqual(text.render("{1} · {0} types selected"), "文档 {1} 100% %@ · 8 types selected")
  }

  func testEnglishResourcesAndLabels() throws {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/en.lproj")
    let bundle = try XCTUnwrap(Bundle(url: folder))
    for page in Page.allCases {
      XCTAssertNotEqual(AppLanguage.english.text(page.rawValue, bundle: bundle), page.rawValue)
      XCTAssertEqual(AppLanguage.chinese.text(page.rawValue, bundle: bundle), page.rawValue)
    }
    XCTAssertEqual(AppLanguage.english.text("在终端中打开", bundle: bundle), "Open in Terminal")
    let data = try Data(contentsOf: folder.appendingPathComponent("Localizable.strings"))
    let pairs = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
    let args = try NSRegularExpression(pattern: #"[{][0-9]+[}]|%[.0-9]*[fg]"#)
    func tokens(_ value: String) -> [String] {
      args.matches(in: value, range: NSRange(value.startIndex..., in: value))
        .map { (value as NSString).substring(with: $0.range) }.sorted()
    }
    for (key, value) in pairs {
      XCTAssertFalse(value.isEmpty, key)
      XCTAssertEqual(tokens(key), tokens(value), key)
    }
    if let app = ProcessInfo.processInfo.environment["DESKPILOT_TEST_APP"] {
      let ext = app + "/Contents/Library/LoginItems/DeskPilotFinder.app/Contents/PlugIns/DeskFinder.appex"
      for path in [app, ext, ext + "/Contents/XPCServices/Launcher.xpc"] {
        let root = URL(fileURLWithPath: path).appendingPathComponent("Contents/Resources")
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("en.lproj/Localizable.strings")), data)
        for language in ["en", "zh-Hans"] {
          XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(language + ".lproj/InfoPlist.strings").path))
        }
      }
    }
  }

  func testLocaleDoesNotChangeDeviceMatchingOrCustomNames() {
    XCTAssertTrue(RemoteDevice.matches("小米蓝牙语音遥控器"))
    XCTAssertTrue(RemoteDevice.matches("Xiaomi Bluetooth Remote 2 Pro"))
    XCTAssertEqual(MenuEntry(name: "概览").displayName, "概览")
    XCTAssertEqual(Rule(name: "通用").displayName, "通用")
    XCTAssertEqual(SceneKind.background.rawValue, "空白处")
    XCTAssertEqual(RemoteKey.voice.rawValue, "语音")
  }
}
