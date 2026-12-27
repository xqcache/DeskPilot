import SwiftUI

struct RemoteProfileChoices: View {
  @ObservedObject var model: Model

  private func choice(_ name: String, id: UUID?) -> some View {
    Button {
      model.remotePrefs.selectProfile(id)
    } label: {
      if model.remotePrefs.selectedProfileID == id {
        Label(name, systemImage: "checkmark")
      } else {
        Text(name)
      }
    }
  }

  var body: some View {
    choice(RemotePreferences.defaultName.uiText, id: nil)
    ForEach(model.remotePrefs.profiles ?? []) { item in
      choice(item.name, id: item.id)
    }
  }
}

enum ProfileOperation: String, Identifiable {
  case create = "新建配置"
  case copy = "复制当前配置"
  case rename = "重命名配置"
  var id: Self { self }
}

struct RemoteProfileEditor: View {
  @ObservedObject var model: Model
  let operation: ProfileOperation
  @Environment(\.dismiss) private var dismiss
  @FocusState private var focused: Bool
  @State private var name: String

  init(model: Model, operation: ProfileOperation) {
    self.model = model
    self.operation = operation
    let current = model.remotePrefs.profileName
    switch operation {
    case .create: _name = State(initialValue: "")
    case .copy: _name = State(initialValue: String(current.prefix(37)) + L(" 副本"))
    case .rename: _name = State(initialValue: current)
    }
  }
  private var problem: String? {
    model.remotePrefs.nameProblem(name, renaming: operation == .rename)
  }
  private var note: String {
    switch operation {
    case .create: return L("从默认按键开始。创建后自动切换到新配置。")
    case .copy: return L("复制「\(model.remotePrefs.profileName)」的按键和应用配置，之后可分别编辑。")
    case .rename: return L("仅修改名称，已设置的按键和应用配置保持不变。")
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 12) {
        PageIcon(page: .remote, size: 36)
        Text(operation.rawValue.uiText).font(.title3.bold())
      }
      VStack(alignment: .leading, spacing: 8) {
        Text(L("配置名称")).fontWeight(.medium)
        TextField(L("例如 影音、演示、阅读"), text: $name)
          .textFieldStyle(.roundedBorder).controlSize(.large).focused($focused)
        if !name.isEmpty, let problem {
          Text(problem).foregroundStyle(.orange).font(.callout)
        } else {
          Text(note).font(.callout).foregroundStyle(Color.quiet).fixedSize(
            horizontal: false, vertical: true)
        }
      }
      HStack {
        Spacer()
        Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(operation == .rename ? L("保存") : L("创建")) {
          guard problem == nil else { return }
          if operation == .rename {
            model.remotePrefs.renameProfile(name)
          } else {
            model.remotePrefs.addProfile(name, copying: operation == .copy)
          }
          dismiss()
        }.buttonStyle(Pill(primary: true)).keyboardShortcut(.defaultAction).disabled(problem != nil)
      }.buttonStyle(Pill())
    }.padding(24).frame(width: 416).background(Color.paper).onAppear { focused = true }
  }
}
