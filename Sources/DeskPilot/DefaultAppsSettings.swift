import SwiftUI
import UniformTypeIdentifiers

struct DefaultAppsSettings: View {
  var client: DefaultAppClient = .system
  @AppStorage("finderExtraExtensions") private var extra = ""
  @State private var rows = [FileAssociation]()
  @State private var query = ""
  @State private var adding = false
  @State var group: ExtensionGroup = .all
  @State private var editing: AssociationEdit?
  @State private var queued: AssociationEdit?
  @State private var notice = ""

  private var extensions: [String] { extra.split(separator: " ").map(String.init) }
  private func reload() {
    rows = FileAssociation.list(custom: extensions, current: client.current)
  }

  var body: some View {
    let visible = rows.filter { group.includes($0) && $0.matches(query) }
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 12) {
        HStack(spacing: 7) {
          Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet)
          TextField(L("搜索后缀名、类型或应用"), text: $query).textFieldStyle(.plain)
          if !query.isEmpty {
            Button {
              query = ""
            } label: {
              Image(systemName: "xmark.circle.fill").foregroundStyle(Color.quiet)
            }.buttonStyle(.plain).help(L("清除搜索"))
          }
        }.padding(.horizontal, 12).frame(maxWidth: 300).frame(height: 32)
          .background(Color.soft, in: RoundedRectangle(cornerRadius: 10))
        groups
        if group != .all && !visible.isEmpty {
          Button(query.trimmed.isEmpty ? L("整组更改…") : L("更改筛选结果…")) {
            editing = AssociationEdit(rows: visible, group: group)
          }.buttonStyle(.plain).foregroundStyle(Color.textInk)
            .font(.system(size: 13, weight: .medium)).fixedSize()
        }
        Spacer(minLength: 0)
        Button(L("刷新"), systemImage: "arrow.clockwise") {
          notice = ""
          reload()
        }.buttonStyle(Pill())
        Button(L("添加后缀"), systemImage: "plus") { adding = true }.buttonStyle(Pill(primary: true))
      }
      if !notice.isEmpty {
        Label(notice, systemImage: "checkmark.circle.fill").font(.callout).foregroundStyle(.green)
      }
      Box(inset: 18) {
        HStack(spacing: 14) {
          HStack(spacing: 5) {
            Text(L("文件后缀"))
            Image(systemName: "arrow.up").font(.system(size: 10, weight: .semibold))
          }.frame(maxWidth: .infinity, alignment: .leading)
          Text(L("当前默认应用")).frame(maxWidth: .infinity, alignment: .leading)
          Text(L("\(visible.count) 类")).frame(width: 76, alignment: .trailing)
        }.font(.system(size: 12.5)).foregroundStyle(Color.quiet).frame(height: 42)
        if visible.isEmpty {
          Hairline()
          Text(L("没有匹配的文件类型，可点击「添加后缀」。")).foregroundStyle(Color.quiet)
            .frame(maxWidth: .infinity, minHeight: 96)
        }
        ForEach(visible) { row in
          Hairline()
          HStack(spacing: 14) {
            HStack(spacing: 12) {
              Image(nsImage: NSWorkspace.shared.icon(for: row.type)).resizable().frame(
                width: 32, height: 32)
              Caption(title: row.title, note: row.detail)
            }.frame(maxWidth: .infinity, alignment: .leading).help(row.title + " · " + row.id)
            HStack(spacing: 10) {
              if let app = row.application {
                ApplicationIcon(url: app)
              } else {
                Badge(symbol: "app.dashed", color: .gray, size: 24).frame(width: 30)
              }
              Text(row.appName).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(row.application == nil ? Color.quiet : Color.textInk)
            }.frame(maxWidth: .infinity, alignment: .leading).help(row.application?.path ?? L("未设置"))
            Button(L("更改…")) { editing = AssociationEdit(rows: [row]) }.buttonStyle(Pill(small: true))
              .frame(
                width: 76, alignment: .trailing
              )
              .accessibilityLabel(L("更改 \(row.title) 的默认应用"))
          }.frame(minHeight: 62).contentShape(Rectangle()).onTapGesture {
            editing = AssociationEdit(rows: [row])
          }
        }
      }
    }.padding(.top, 18).onAppear { reload() }
      .onReceive(
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
      ) { _ in
        if editing == nil && !adding {
          notice = ""
          reload()
        }
      }
      .sheet(
        isPresented: $adding,
        onDismiss: {
          if let queued {
            editing = queued
            self.queued = nil
          }
        }
      ) {
        AddExtensions(initial: visible.isEmpty ? query : "", existing: rows, onAdd: add)
      }
      .sheet(item: $editing, onDismiss: reload) { edit in
        DefaultAppPicker(
          edit: edit, client: client,
          remove: {
            guard let item = edit.rows.first, item.custom else { return }
            extra = extensions.filter { FileAssociation.type(for: $0) != item.type }.joined(
              separator: " ")
            notice = L("已从列表移除 \(item.title)，系统默认应用保持不变。")
          },
          onChange: { count, url in
            notice = L("已将 \(count) 类文件的默认应用设为 \(FileAssociation.name(url))。")
          })
      }
  }

  private func add(_ new: [String], configure: Bool) {
    guard !new.isEmpty else { return }
    let updated = extensions + new
    extra = updated.joined(separator: " ")
    notice = ""
    query = ""
    group = .custom
    rows = FileAssociation.list(custom: updated, current: client.current)
    if configure {
      let justAdded = rows.filter { $0.custom && new.contains($0.suffixes[0]) }
      if !justAdded.isEmpty {
        queued = AssociationEdit(rows: justAdded, group: justAdded.count > 1 ? .custom : nil)
      }
    }
  }

  private var groups: some View {
    Menu {
      Picker(L("文件分组"), selection: $group) {
        ForEach(ExtensionGroup.allCases, id: \.self) { value in
          Label(value.rawValue.uiText, systemImage: value.symbol).tag(value)
        }
      }.pickerStyle(.inline).labelsHidden()
    } label: {
      HStack(spacing: 7) {
        Image(systemName: group.symbol)
        Text(group.rawValue.uiText)
        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).padding(
          .leading, 3)
      }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 13).frame(height: 32)
        .foregroundStyle(Color.textInk)
        .background(group == .all ? Color.paper : Color.action.opacity(0.09), in: Capsule())
        .overlay(Capsule().stroke(group == .all ? Color.strokeLine : Color.action.opacity(0.3)))
    }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
      .accessibilityLabel(L("文件分组")).accessibilityValue(group.rawValue.uiText)
      .onChange(of: group) { _, _ in notice = "" }
  }
}

struct ApplicationIcon: View {
  let url: URL
  var body: some View {
    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
      .interpolation(.high).frame(width: 30, height: 30).accessibilityHidden(true)
  }
}

struct AddExtensions: View {
  @Environment(\.dismiss) private var dismiss
  @State private var input: String
  @State private var error = ""
  @FocusState private var focused: Bool
  let existing: [FileAssociation]
  let onAdd: ([String], Bool) -> Void

  init(initial: String = "", existing: [FileAssociation], onAdd: @escaping ([String], Bool) -> Void)
  {
    _input = State(initialValue: initial)
    self.existing = existing
    self.onAdd = onAdd
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Label(L("添加文件后缀"), systemImage: "doc.badge.plus").font(.title3.bold())
      TextField(L("例如  .plist, .tex"), text: $input).focused($focused).textFieldStyle(
        .roundedBorder
      )
      .onChange(of: input) { _, _ in error = "" }
      Text(L("多个后缀用空格或逗号分隔。已添加的后缀会自动跳过。"))
        .foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
      if !error.isEmpty { Text(error).foregroundStyle(.orange) }
      HStack {
        Spacer()
        Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L("仅添加")) { submit(configure: false) }.disabled(input.trimmed.isEmpty)
        Button(L("添加并设置…")) { submit(configure: true) }
          .keyboardShortcut(.defaultAction).disabled(input.trimmed.isEmpty)
      }
    }.padding(24).frame(width: 410).onAppear { focused = true }
  }

  private func submit(configure: Bool) {
    do {
      let fresh = try FileAssociation.additions(input, existing: existing)
      if !fresh.isEmpty { onAdd(fresh, configure) }
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
