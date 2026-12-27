import AppKit

/// Keep the last saved selection independent from an unsaved new rule or copy.
final class RuleEditor: ObservableObject {
  @Published var draft = Rule()
  @Published private(set) var original = Rule()
  @Published private(set) var hasSelection = false
  private(set) var selectedID: UUID?
  var dirty: Bool { hasSelection && draft != original }
  var existing: Bool { hasSelection && selectedID == draft.id }

  func select(_ rule: Rule?, in rules: [Rule]) {
    hasSelection = rule != nil
    draft = rule ?? Rule()
    original = draft
    if rule == nil {
      selectedID = nil
    } else if rules.contains(where: { $0.id == draft.id }) {
      selectedID = draft.id
    }
  }
  func copyRule() -> Rule {
    var copy = original
    copy.id = UUID()
    copy.name += L(" 副本")
    copy.combo = nil
    return copy
  }
  func restore(from rules: [Rule]) {
    select(rules.first(where: { $0.id == selectedID }) ?? rules.first, in: rules)
  }
  func canLeave() -> Bool {
    guard dirty else { return true }
    let alert = NSAlert()
    alert.messageText = L("放弃未保存的更改？")
    alert.addButton(withTitle: L("继续编辑"))
    alert.addButton(withTitle: L("放弃更改"))
    return alert.runModal() == .alertSecondButtonReturn
  }
}
