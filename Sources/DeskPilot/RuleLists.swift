import SwiftUI

struct RuleLists: View {
  @ObservedObject var model: Model
  @ObservedObject var store: Store
  @State var editing: EditSession?
  @State var removal: MenuEntry?
  @State var expanded = Set<UUID>()
  @State var scene = SceneKind.background
  @State var preview: UUID?
  @State var detail = ""
  var finder: Bool { model.page == .finder }
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack {
        Text(finder ? "菜单项" : "全局快捷键").font(.sectionTitle)
        if !finder { Text("\(store.rules.count)").foregroundStyle(Color.quiet) }
        Spacer()
        if finder {
          Button("新建分组", systemImage: "folder.badge.plus") {
            editing = EditSession(item: MenuEntry(name: "", group: true))
          }.buttonStyle(Pill())
        }
        Button(finder ? "添加菜单项" : "新增快捷键", systemImage: "plus") {
          editing = EditSession(item: MenuEntry(name: ""), finder: finder)
        }.buttonStyle(Pill(primary: true))
      }
      if finder {
        finderRows
        previewPanel
      } else {
        shortcuts
      }
    }.padding(.top, 15)
      .onAppear {
        if finder, let group = model.tree.children(nil).first(where: \.group) {
          expanded.insert(group.id)
          preview = group.id
        }
      }.onChange(of: scene) { _, _ in
        preview = model.tree.children(nil, scene).first(where: \.group)?.id
        detail = ""
      }
      .onChange(of: model.tree) { old, new in
        detail = ""
        preview = model.tree.children(nil, scene).first(where: \.group)?.id
        for e in new.entries where !old.entries.contains(e) {
          if e.group { expanded.insert(e.id) }
          if let parent = e.parent { expanded.insert(parent) }
        }
      }.sheet(item: $editing) { session in
        Editor(
          store: store, runner: store.runner, model: model, item: session.item,
          finder: session.finder
        )
      }
      .alert(
        "确认\(removal?.group == true ? "解散":"删除")“\(removal?.name ?? "")”？",
        isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
        presenting: removal
      ) { item in
        Button("取消", role: .cancel) {}
        Button(item.group ? "解散分组" : "删除", role: .destructive) {
          if finder {
            model.commit { $0.remove(item.id) }
          } else if let e = store.delete(item.rule) {
            model.message = e
          }
        }
      } message: { item in
        Text(item.group ? "子菜单项将移回一级菜单，配置和启用状态都会保留。" : "此操作无法撤销。")
      }
  }
  func previewList(_ list: [MenuEntry]) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      if list.isEmpty { Text("没有匹配的菜单").foregroundStyle(.secondary) }
      ForEach(list) { e in
        Button {
          if e.group {
            preview = e.id
          } else {
            detail = e.name + " · " + e.detail + "\n" + e.describe(scene)
          }
        } label: {
          HStack {
            MenuItemIcon(item: e, compact: true).frame(width: 18)
            Text(e.name).lineLimit(1)
            Spacer()
            if e.group { Image(systemName: "chevron.right") }
          }
          .padding(7).contentShape(Rectangle()).background(
            preview == e.id ? Color.blue : Color.clear, in: RoundedRectangle(cornerRadius: 6)
          ).foregroundStyle(preview == e.id ? Color.white : Color.primary)
        }.buttonStyle(.plain).onHover { inside in
          if inside { if e.group { preview = e.id } else if e.parent == nil { preview = nil } }
        }
      }
    }.padding(6).frame(maxWidth: 238).background(
      .regularMaterial, in: RoundedRectangle(cornerRadius: 12)
    ).shadow(color: .black.opacity(0.12), radius: 7, y: 3)
  }

  var shortcuts: some View {
    VStack(alignment: .leading, spacing: 16) {
      Box {
        if store.rules.isEmpty {
          Text("还没有快捷键，点击右上角添加。").foregroundStyle(Color.quiet).frame(height: 88)
        } else {
          HStack(spacing: 14) {
            Text("动作")
            Spacer()
            Text("组合键").frame(width: 226)
            Text("启用").frame(width: 36)
            Color.clear.frame(width: 26, height: 1)
          }.font(.system(size: 12)).foregroundStyle(Color.quiet).frame(height: 47)
          ForEach(store.rules) { r in
            Hairline()
            keyRow(r)
          }
        }
      }
      if !store.message.isEmpty { Text(store.message).foregroundStyle(.orange) }
      if !store.errors.isEmpty {
        HStack {
          Text("请先退出占用组合键的应用，再点击重试。").foregroundStyle(.orange)
          Button("重试注册") { store.reconcile() }.buttonStyle(Pill())
        }
      } else if !store.rules.isEmpty {
        let count = store.rules.filter(\.enabled).count
        Label(
          store.paused ? "快捷键已暂停" : "已注册 \(count) 条快捷键",
          systemImage: store.paused ? "pause.circle" : "checkmark.circle"
        )
        .foregroundStyle(store.paused ? Color.quiet : Color.green).font(.system(size: 13))
      }
    }
  }
  func keyRow(_ r: Rule) -> some View {
    let edit = { editing = EditSession(item: MenuEntry(name: r.name, rule: r), finder: false) }
    let name = r.kind == .app ? TargetApp(r.appID).name : r.kind.title
    let action = r.kind == .appleScript && !r.fromFile ? "直接输入" : r.summary
    return HStack(spacing: 14) {
      Button(action: edit) {
        HStack(spacing: 15) {
          RuleImage(rule: r, size: 40)
          Caption(title: r.name, note: store.errors[r.id] ?? name + "  ·  " + action)
          Spacer(minLength: 0)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
      Group { if let combo = r.combo { KeyCaps(combo: combo) } else { Text("未设置") } }.frame(
        width: 226)
      Toggle(
        r.name,
        isOn: Binding(
          get: { r.enabled },
          set: { v in
            var copy = r
            copy.enabled = v
            model.message = store.save(copy) ?? ""
          })
      ).toggleStyle(PilotSwitch())
      more(r.name) {
        Button("编辑快捷键", systemImage: "pencil", action: edit)
        Button("复制", systemImage: "doc.on.doc") {
          var copy = r
          copy.id = UUID()
          copy.name += " 副本"
          copy.combo = nil
          editing = EditSession(item: MenuEntry(name: copy.name, rule: copy), finder: false)
        }
        Divider()
        Button("删除…", systemImage: "trash", role: .destructive) {
          removal = MenuEntry(name: r.name, rule: r)
        }
      }
    }.frame(minHeight: 78)
  }
  var finderRows: some View {
    Box(inset: 12) {
      if model.tree.entries.isEmpty {
        Text("还没有右键菜单。").foregroundStyle(Color.quiet).frame(height: 85)
      }
      ForEach(model.tree.children(nil)) { entry in
        if entry.id != model.tree.children(nil).first?.id { Hairline().padding(.horizontal, 9) }
        menuRow(entry)
        if entry.group && expanded.contains(entry.id) {
          ForEach(model.tree.children(entry.id)) { kid in menuRow(kid).padding(.leading, 36) }
          HStack(spacing: 22) {
            Button("添加子菜单项", systemImage: "plus") {
              editing = EditSession(item: MenuEntry(parent: entry.id, name: ""))
            }
            Button("添加文件类型", systemImage: "doc.badge.plus") {
              editing = EditSession(item: MenuEntry(parent: entry.id, name: "创建 TXT", ext: "txt"))
            }
          }.font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.textInk).buttonStyle(
            .plain
          ).padding(.leading, 62).frame(height: 36)
        }
      }
    }
  }
  func menuRow(_ e: MenuEntry) -> some View {
    let edit = { editing = EditSession(item: e) }
    let peers = model.tree.children(e.parent)
    return HStack(spacing: 14) {
      Button {
        if e.group {
          if !expanded.insert(e.id).inserted { expanded.remove(e.id) }
          preview = e.id
        } else {
          edit()
        }
      } label: {
        HStack(spacing: 10) {
          if e.parent != nil {
            Image(systemName: "arrow.turn.down.right").foregroundStyle(Color.quiet.opacity(0.65))
              .frame(width: 15)
          } else {
            Image(systemName: expanded.contains(e.id) ? "chevron.down" : "chevron.right").font(
              .caption.bold()
            ).opacity(e.group ? 1 : 0).frame(width: 12)
          }
          MenuItemIcon(item: e)
          Text(e.name).font(.system(size: 14, weight: e.parent == nil ? .medium : .regular))
            .lineLimit(1).help(e.name)
          if e.group {
            Text("\(model.tree.children(e.id).count) 项").foregroundStyle(Color.quiet).font(.caption)
          }
          Spacer(minLength: 0)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).help(e.group ? "展开或收起分组" : e.detail)
      Toggle(
        e.name,
        isOn: Binding(
          get: { e.enabled },
          set: { v in
            model.commit { tree in
              if let i = tree.entries.firstIndex(where: { $0.id == e.id }) {
                tree.entries[i].enabled = v
              }
            }
          })
      ).toggleStyle(PilotSwitch(small: true))
      more(e.name) {
        Button(e.group ? "编辑分组" : "编辑菜单项", systemImage: "pencil", action: edit)
        Button(e.group ? "添加子菜单项" : "复制", systemImage: e.group ? "plus" : "doc.on.doc") {
          if e.group {
            expanded.insert(e.id)
            editing = EditSession(item: MenuEntry(parent: e.id, name: ""))
          } else {
            var copy = e
            copy.id = UUID()
            copy.name += " 副本"
            editing = EditSession(item: copy)
          }
        }
        Divider()
        Button("上移", systemImage: "chevron.up") { model.commit { $0.move(e, -1) } }.disabled(
          peers.first == e)
        Button("下移", systemImage: "chevron.down") { model.commit { $0.move(e, 1) } }.disabled(
          peers.last == e)
        Divider()
        Button(e.group ? "解散分组…" : "删除…", systemImage: "trash", role: .destructive) { removal = e }
      }
    }.padding(.trailing, 8).frame(minHeight: 43)
  }
  func more<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    Menu(content: content) {
      Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold)).foregroundStyle(
        Color.quiet
      ).frame(width: 26, height: 30).contentShape(Rectangle())
    }
    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help(
      title + " · 更多操作"
    ).accessibilityLabel(title + " · 更多操作")
  }
  var previewPanel: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("右键预览").font(.sectionTitle)
        Text("仅预览，不会执行动作").font(.system(size: 12)).foregroundStyle(Color.quiet)
        Spacer()
        Picker("预览场景", selection: $scene) {
          ForEach(SceneKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.labelsHidden().pickerStyle(.segmented).controlSize(.large).frame(width: 300)
      }
      HStack(spacing: 0) {
        VStack(spacing: 9) {
          Image(systemName: scene == .file ? "doc.fill" : "folder.fill").font(.system(size: 39))
            .foregroundStyle(.white)
          Text(scene == .background ? "当前文件夹" : scene.rawValue).font(
            .system(size: 13, weight: .medium))
        }.frame(width: 143)
        previewList(model.tree.children(nil, scene))
        if let id = preview, !model.tree.children(id, scene).isEmpty {
          previewList(model.tree.children(id, scene)).offset(x: -4, y: 7)
        }
      }.padding(19).frame(maxWidth: .infinity, minHeight: 158, alignment: .leading)
        .background(
          LinearGradient(
            colors: [Color.pilot(0xCAE6FF, 0x305581), Color.pilot(0xB7C2F3, 0x393D72)],
            startPoint: .topLeading, endPoint: .bottomTrailing),
          in: RoundedRectangle(cornerRadius: 16))
      if !detail.isEmpty {
        Text("路径示例 · " + detail).foregroundStyle(Color.quiet).textSelection(.enabled)
      }
    }.padding(.top, 3)
  }
}
