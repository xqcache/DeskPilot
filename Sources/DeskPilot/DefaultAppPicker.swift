import SwiftUI
import UniformTypeIdentifiers

struct AssociationEdit: Identifiable {
  let id = UUID()
  let rows: [FileAssociation]
  var group: ExtensionGroup? = nil
}

struct DefaultAppPicker: View {
  @Environment(\.dismiss) private var dismiss
  let edit: AssociationEdit
  let client: DefaultAppClient
  let remove: () -> Void
  let onChange: (Int, URL) -> Void
  @State private var selectedIDs: Set<String>
  @State private var selection: URL?
  @State private var manual: URL?
  @State private var applying = false
  @State private var report: DefaultAppClient.Result?
  private let candidates: [String: [URL]]

  init(
    edit: AssociationEdit, client: DefaultAppClient, remove: @escaping () -> Void,
    onChange: @escaping (Int, URL) -> Void
  ) {
    self.edit = edit
    self.client = client
    self.remove = remove
    self.onChange = onChange
    _selectedIDs = State(initialValue: Set(edit.rows.map(\.id)))
    _selection = State(initialValue: edit.group == nil ? edit.rows.first?.application : nil)
    candidates = Dictionary(
      uniqueKeysWithValues: edit.rows.map { ($0.id, client.options(for: $0)) })
  }

  private var targets: [FileAssociation] { edit.rows.filter { selectedIDs.contains($0.id) } }
  private var batch: Bool { edit.group != nil }
  private var canApply: Bool {
    guard let selection else { return false }
    return targets.contains { !DefaultAppClient.same($0.application, selection) }
  }
  private struct Option: Identifiable {
    let url: URL
    var count: Int
    var defaults = 0
    var id: String { url.standardizedFileURL.path }
  }
  private var options: [Option] {
    // For groups, prefer apps already used for most of these files.
    var values = [Option]()
    for row in targets {
      for url in candidates[row.id] ?? [] {
        let used = DefaultAppClient.same(row.application, url) ? 1 : 0
        if let i = values.firstIndex(where: { DefaultAppClient.same($0.url, url) }) {
          values[i].count += 1
          values[i].defaults += used
        } else {
          values.append(Option(url: url, count: 1, defaults: used))
        }
      }
    }
    if batch { values.sort { ($0.defaults, $0.count) > ($1.defaults, $1.count) } }
    if let manual {
      let index = values.firstIndex(where: { DefaultAppClient.same($0.url, manual) })
      let first = index.map { values.remove(at: $0) } ?? Option(url: manual, count: 0)
      values.insert(first, at: 0)
    }
    return values
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 12) {
        if let group = edit.group {
          Badge(
            symbol: group == .images ? "photo.on.rectangle" : group.symbol, color: .blue, size: 39)
        } else if let row = edit.rows.first {
          Image(nsImage: NSWorkspace.shared.icon(for: row.type)).resizable().frame(
            width: 42, height: 42)
        }
        VStack(alignment: .leading, spacing: 5) {
          Text(L("更改默认打开方式")).font(.title3.bold())
          Text(edit.group?.rawValue.uiText ?? edit.rows.first?.detail ?? "").foregroundStyle(Color.quiet)
            .lineLimit(2)
        }
      }
      if let group = edit.group {
        suffixSelection(group)
      } else if let row = edit.rows.first {
        Text(L("此更改适用于 Mac 上的所有 \(row.suffixes.map{"."+$0}.joined(separator:"、")) 文件。"))
          .fixedSize(horizontal: false, vertical: true)
      }
      applicationList
      HStack(spacing: 12) {
        if !batch, edit.rows.first?.custom == true {
          Button(L("从列表移除")) {
            remove()
            dismiss()
          }.buttonStyle(InlineAction())
            .help(L("仅从列表中移除，保留当前的系统默认应用"))
        }
        Spacer()
        if applying { ProgressView().controlSize(.small) }
        Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L("设为默认")) { apply() }.keyboardShortcut(.defaultAction).disabled(!canApply)
      }
    }.padding(24).frame(width: 460).disabled(applying).interactiveDismissDisabled(applying)
      .alert(
        L("默认应用设置结果"), isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } }),
        presenting: report
      ) { _ in
        Button(L("好")) { dismiss() }
      } message: { result in
        let rest = result.failures.count > 4 ? L("\n另有 \(result.failures.count-4) 类未更改。") : ""
        Text(
          (result.cancelled ? L("操作已取消。") : "")
            + L("已确认 \(result.completed) 类，\(result.failures.count) 类未能确认。\n")
            + result.failures.prefix(4).joined(separator: "\n") + rest)
      }
  }

  @ViewBuilder private func suffixSelection(_ group: ExtensionGroup) -> some View {
    HStack {
      Text(L("已选 \(selectedIDs.count) 类\(group.rawValue.uiText)文件")).font(.system(size: 13, weight: .medium))
      Spacer()
      Button(L("全选")) { selectedIDs = Set(edit.rows.map(\.id)) }.foregroundStyle(Color.textInk)
      Text("·").foregroundStyle(Color.quiet)
      Button(L("清空")) { selectedIDs.removeAll() }.foregroundStyle(Color.textInk)
    }.buttonStyle(.plain).tint(Color.action).padding(.bottom, -5)
    ScrollView {
      LazyVGrid(
        columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12
      ) {
        ForEach(edit.rows) { row in
          Toggle(
            row.title,
            isOn: Binding(
              get: { selectedIDs.contains(row.id) },
              set: { new in
                if new { selectedIDs.insert(row.id) } else { selectedIDs.remove(row.id) }
              })
          ).toggleStyle(.checkbox).lineLimit(1).truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading).help(row.title + " · " + row.appName)
        }
      }.padding(.horizontal, 16).padding(.vertical, 15)
    }.frame(height: CGFloat(min(6, (edit.rows.count + 1) / 2)) * 29 + 20)
      .background(Color.paper, in: RoundedRectangle(cornerRadius: 12))
      .onChange(of: selectedIDs) { _, _ in
        if let selection, !options.contains(where: { DefaultAppClient.same($0.url, selection) }) {
          self.selection = nil
        }
      }
    HStack {
      Text(L("选择应用")).font(.system(size: 13, weight: .medium))
      Spacer()
      Button(L("从访达选择…")) { chooseApplication() }.buttonStyle(.plain).foregroundStyle(Color.textInk)
    }.padding(.bottom, -5)
  }

  private var applicationList: some View {
    let choices = options
    let count = selectedIDs.count
    return ScrollViewReader { reader in
      ScrollView {
        VStack(spacing: 2) {
          if choices.isEmpty {
            Text(count == 0 ? L("请先选择文件类型。") : L("没有推荐的应用，请从访达选择。"))
              .foregroundStyle(Color.quiet).padding(.vertical, 16)
          }
          ForEach(choices) { option in
            let selected = DefaultAppClient.same(option.url, selection)
            Button {
              selection = option.url
            } label: {
              HStack(spacing: 12) {
                ApplicationIcon(url: option.url)
                Text(FileAssociation.name(option.url)).lineLimit(1).truncationMode(.middle)
                if !batch, DefaultAppClient.same(option.url, edit.rows.first?.application) {
                  Text(L("当前默认")).font(.caption).foregroundStyle(Color.quiet)
                } else if batch && option.count < count {
                  Text(L("系统推荐 \(option.count)/\(count) 类")).font(.caption).foregroundStyle(
                    Color.quiet)
                }
                Spacer()
                if selected {
                  Image(systemName: "checkmark").foregroundStyle(Color.action).fontWeight(.semibold)
                }
              }.padding(.horizontal, 10).frame(height: 44)
                .background(
                  selected ? Color.action.opacity(0.11) : .clear,
                  in: RoundedRectangle(cornerRadius: 9)
                )
                .contentShape(Rectangle())
            }.buttonStyle(.plain).help(option.url.path).accessibilityAddTraits(
              selected ? .isSelected : [])
          }
          if !batch {
            Button(L("从访达选择其他应用…"), systemImage: "folder") { chooseApplication() }.buttonStyle(.plain)
              .foregroundStyle(Color.textInk).frame(maxWidth: .infinity, alignment: .leading)
              .padding(12)
          }
        }.padding(6)
      }.frame(height: batch ? 194 : 265).background(
        Color.paper, in: RoundedRectangle(cornerRadius: 12)
      )
      .onChange(of: manual) { _, url in
        if let url { reader.scrollTo(url.standardizedFileURL.path, anchor: .top) }
      }
    }
  }
  private func chooseApplication() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.applicationBundle]
    panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
    panel.prompt = L("选择")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    manual = url
    selection = url
  }
  private func apply() {
    guard let selection, canApply, !applying else { return }
    let items = targets
    applying = true
    Task { @MainActor in
      let result = await client.apply(selection, to: items)
      applying = false
      if result.cancelled || !result.failures.isEmpty {
        report = result
      } else {
        onChange(result.completed, selection)
        dismiss()
      }
    }
  }
}
