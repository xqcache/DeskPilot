import AppKit
import SwiftUI

enum ScriptSyntax {
  case appleScript, shell
  static let lengthLimit = 16_384
  static let tokenLimit = 1_024
  enum Token { case keyword, literal, comment, variable }
  // A single ordered scan protects strings and comments from keyword matches.
  private static let applePattern = try! NSRegularExpression(
    pattern:
      ##"(?i)(--[^\r\n]*|#[^\r\n]*|\(\*[\s\S]*?(?:\*\)|\z))|("(?:\\.|[^"\\\r\n])*"?|\|[^|\r\n]*\|)|\b(?:tell|application|end|activate|make|new|window|do|script|shell|set|to|of|on|run|open|return|if|then|else|repeat|with|while|until|from|in|try|error|exit|next|whose|where|as|is|not|and|or|true|false|missing|value|delay|display|dialog|choose|using|terms|my|me|its|get|property|local|global|use|timeout|without|ignoring|considering|count|copy|into|the|it|every|exists|target|frontmost|quit|launch)\b"##
  )
  private static let shellPattern = try! NSRegularExpression(
    pattern:
      ##"(?m)((?:^|(?<=[\s;|&()]))#[^\r\n]*)|('.*?'|'[^\r\n]*$|"(?:\\.|[^"\\\r\n])*"?)|(\$(?:[a-zA-Z_]\w*|\{[^}\r\n]*\}|[0-9?#@$!*-]))|(?<![\w./-])(?:if|then|elif|else|fi|for|in|do|done|while|until|case|esac|function|return|break|continue|exit|export|local|unset|source|alias|set|cd|echo|printf|read|exec|test|true|false)(?![\w./-])"##
  )

  // Enumerate without retaining a match array. A dense paste has a fixed styling budget.
  func scan(_ source: String, apply: @escaping (NSRange, Token) -> Void) {
    let length = source.utf16.count
    guard length > 0, length <= Self.lengthLimit else { return }
    let regex = self == .shell ? Self.shellPattern : Self.applePattern
    var count = 0
    regex.enumerateMatches(in: source, range: NSRange(location: 0, length: length)) { m, _, stop in
      guard let m else { return }
      let token: Token
      if m.range(at: 1).location != NSNotFound {
        token = .comment
      } else if m.range(at: 2).location != NSNotFound {
        token = .literal
      } else if self == .shell && m.range(at: 3).location != NSNotFound {
        token = .variable
      } else {
        token = .keyword
      }
      apply(m.range, token)
      count += 1
      if count >= Self.tokenLimit { stop.pointee = true }
    }
  }
}

struct ScriptEditor: NSViewRepresentable {
  @Binding var text: String
  let syntax: ScriptSyntax
  final class Coordinator: NSObject, NSTextViewDelegate {
    var parent: ScriptEditor
    var pending: DispatchWorkItem?
    init(_ p: ScriptEditor) { parent = p }
    func textDidChange(_ notification: Notification) {
      guard let view = notification.object as? NSTextView else { return }
      parent.text = view.string
      pending?.cancel()
      let task = DispatchWorkItem { [weak self, weak view] in
        if let view, !view.hasMarkedText() { self?.color(view) }
      }
      pending = task
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: task)
    }
    func color(_ view: NSTextView) {
      guard let lm = view.layoutManager else { return }
      lm.removeTemporaryAttribute(
        .foregroundColor, forCharacterRange: NSRange(location: 0, length: view.string.utf16.count))
      parent.syntax.scan(view.string) { range, token in
        let color: NSColor
        switch token {
        case .variable: color = .systemBlue
        case .keyword: color = .systemPurple
        case .literal: color = .systemBrown
        case .comment: color = .systemGreen
        }
        lm.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: range)
      }
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NSScrollView {
    let scroller = NSTextView.scrollableTextView()
    let view = scroller.documentView as! NSTextView
    view.drawsBackground = false
    scroller.drawsBackground = false
    view.isRichText = false
    view.allowsUndo = true
    view.usesFindBar = true
    view.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
    view.textContainerInset = NSSize(width: 8, height: 10)
    view.isAutomaticDashSubstitutionEnabled = false
    view.isAutomaticQuoteSubstitutionEnabled = false
    view.isAutomaticTextReplacementEnabled = false
    view.isAutomaticSpellingCorrectionEnabled = false
    view.isContinuousSpellCheckingEnabled = false
    view.isAutomaticLinkDetectionEnabled = false
    view.isAutomaticDataDetectionEnabled = false
    view.isGrammarCheckingEnabled = false
    view.textColor = .textColor
    view.setAccessibilityLabel(syntax == .appleScript ? L("AppleScript 编辑器") : L("Shell 命令编辑器"))
    view.delegate = context.coordinator
    return scroller
  }
  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let view = scroll.documentView as? NSTextView else { return }
    let changed = context.coordinator.parent.syntax != syntax
    context.coordinator.parent = self
    if view.string != text && !view.hasMarkedText() {
      view.string = text
      view.undoManager?.removeAllActions(withTarget: view)
      context.coordinator.color(view)
    } else if changed {
      context.coordinator.color(view)
    }
  }
}
