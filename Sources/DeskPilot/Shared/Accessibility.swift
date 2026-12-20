import AppKit

enum Accessibility {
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
}
