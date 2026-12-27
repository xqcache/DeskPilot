import SwiftUI

struct InputRecorder: View {
  @Binding var recording: Bool
  let save: (Combo) -> Void
  @Environment(\.dismiss) var dismiss
  @State private var listener: Any?
  var body: some View {
    VStack(spacing: 17) {
      Image(systemName: "keyboard").font(.largeTitle)
      Text(L("请按下单键或组合键")).font(.title3)
      HStack {
        Button(L("使用 Esc 键")) {
          save(Combo(53, 0))
          dismiss()
        }
        Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
    }.padding(44).onAppear {
      recording = true
      listener = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
        let combo = Combo(event: event)
        if combo.code != 53 || combo.modifiers != 0 { save(combo) }
        dismiss()
        return nil
      }
    }.onDisappear {
      if let listener { NSEvent.removeMonitor(listener) }
      recording = false
    }
  }
}
