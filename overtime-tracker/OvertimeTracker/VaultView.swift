import SwiftUI

// MARK: - 第三页：账号 / 备忘录
// 分成左右两边竖列排：
// 左边是分类大标题（固定在那里，一列竖着排，点一个就选中，底下 + 新增分类）；
// 右边是这个分类下面一条条的记录，竖着往下排，可以一直往下加，底下 + 新增一条。
// 新增的默认从上往下排（新的在下面）；两边都有「排序」按钮，
// 点开后长按一条就能拖动换位置（长按 0.3 秒震一下拿起来，
// 手指移到哪一行就换到哪，换一个位置震一下）。
// 新建、新增分类、编辑三个面板都是居中的液态玻璃卡片，不是抽屉。

struct VaultView: View {
    @EnvironmentObject private var vault: VaultStore
    @State private var kindFilter: Int = 0 // 0 全部，1 账号，2 文案
    @State private var showSearch: Bool = false
    @State private var searchText: String = ""
    @State private var selectedTag: String? = nil
    @State private var editorItem: VaultItem? = nil
    @State private var editorPreset: (tag: String, kind: VaultKind)? = nil
    @State private var showEditor: Bool = false
    @State private var showNewCategory: Bool = false
    @State private var categoryToDelete: String? = nil
    @State private var showDeleteCategoryConfirm: Bool = false
    @State private var renamingCategory: String? = nil
    @State private var renameCategoryText: String = ""
    @State private var showRenameCategoryAlert: Bool = false
    @State private var reorderCategories: Bool = false
    @State private var reorderEntries: Bool = false
    @State private var draggingEntryID: UUID? = nil
    @State private var draggingEntryY: CGFloat? = nil
    @State private var draggingCategoryTag: String? = nil
    @State private var draggingCategoryY: CGFloat? = nil
    @State private var entryFrames: [String: CGRect] = [:]
    @State private var categoryFrames: [String: CGRect] = [:]

    private var selectedKind: VaultKind? {
        switch kindFilter {
        case 1: return .account
        case 2: return .text
        default: return nil
        }
    }

    private var visibleSections: [VaultSection] {
        vault.sections.filter { selectedKind == nil || $0.kind == selectedKind }
    }

    private var selectedSection: VaultSection? {
        if let tag = selectedTag, let s = visibleSections.first(where: { $0.tag == tag }) { return s }
        return visibleSections.first
    }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // 搜索时：所有分类里的记录一起搜；平时：只看选中的分类
    private var entryItems: [VaultItem] {
        if isSearching {
            return vault.filtered(kind: selectedKind, query: searchText)
        }
        return selectedSection?.items ?? []
    }

    private func addEntry() {
        if let section = selectedSection {
            editorItem = nil
            editorPreset = (section.tag, section.kind)
            showEditor = true
        } else {
            showNewCategory = true
        }
    }

    // 每边的「排序」小按钮：点一下进排序模式，再点一下退出
    private func sortButton(reordering: Binding<Bool>) -> some View {
        Button(action: { reordering.wrappedValue.toggle() }) {
            Text(reordering.wrappedValue ? "完成" : "排序")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .foregroundColor(reordering.wrappedValue ? .white : .blue)
                .background(reordering.wrappedValue ? Color.blue : Color.blue.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 顶栏：标题 + 搜索按钮
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("账号/备忘录")
                            .font(.title2.weight(.bold))
                        Text("记性差到怀疑人生，每天都在失忆边缘")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button(action: {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            showSearch.toggle()
                            if !showSearch { searchText = "" }
                        }
                    }) {
                        Image(systemName: "magnifyingglass")
                            .font(.headline)
                            .frame(width: 38, height: 38)
                            .foregroundColor(showSearch ? .white : .primary)
                            .liquidGlassTint(showSearch ? .blue : .clear, cornerRadius: 19)
                    }
                    .buttonStyle(.plain)
                }

                // 搜索框：点放大镜才出来
                if showSearch {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.secondary)
                        TextField("搜标签、账号、文案、备注", text: $searchText)
                            .textFieldStyle(.plain)
                        if !searchText.isEmpty {
                            Button(action: { searchText = "" }) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .liquidGlass(cornerRadius: 14)
                }

                // 全部 / 账号 / 文案
                GlassSegmented(
                    options: [(0, "全部"), (1, "账号"), (2, "文案")],
                    selection: $kindFilter
                )
                .onChange(of: kindFilter) { _, _ in reorderCategories = false }

                // 左右两边
                HStack(alignment: .top, spacing: 12) {
                    // 左边：分类大标题
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("分类")
                                .font(.headline)
                            Spacer()
                            sortButton(reordering: $reorderCategories)
                                .disabled(kindFilter != 0)
                                .opacity(kindFilter != 0 ? 0.4 : 1)
                        }
                        .padding(.horizontal, 4)

                        ForEach(visibleSections) { section in
                            categoryButton(section)
                        }

                        Button(action: { showNewCategory = true }) {
                            Label("新增分类", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                                .liquidGlass(cornerRadius: 12)
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(width: 128)
                    .coordinateSpace(name: "vaultCategories")
                    .onPreferenceChange(VaultRowFramesKey.self) { categoryFrames = $0 }

                    // 右边：这个分类下面一条条的记录
                    // 顶上的标题行和左边「分类」那行一样高，下面卡片的顶边就对齐了
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(isSearching ? "搜索结果" : (selectedSection?.tag ?? "记录"))
                                .font(.headline)
                            Spacer()
                            sortButton(reordering: $reorderEntries)
                                .disabled(isSearching)
                                .opacity(isSearching ? 0.4 : 1)
                        }
                        .padding(.horizontal, 4)

                        VStack(spacing: 0) {
                            if entryItems.isEmpty {
                                VStack(spacing: 8) {
                                    Image(systemName: "note.text")
                                        .font(.largeTitle)
                                        .foregroundColor(.secondary)
                                    Text(vault.sections.isEmpty
                                         ? "还没有分类，先在左边建一个"
                                         : isSearching ? "没有找到匹配的记录" : "这个分类下面还没有记录，点下面的 + 加一条")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 32)
                            } else {
                                ForEach(Array(entryItems.enumerated()), id: \.element.id) { index, item in
                                    ZStack {
                                        VaultRow(item: item, showTag: isSearching, reordering: reorderEntries, lifted: draggingEntryID == item.id) {
                                            editorItem = item
                                            editorPreset = nil
                                            showEditor = true
                                        }
                                        .offset(y: entryDragOffset(item: item))
                                    }
                                    .background(
                                        GeometryReader { proxy in
                                            Color.clear.preference(
                                                key: VaultRowFramesKey.self,
                                                value: ["entry-\(item.id)": proxy.frame(in: .named("vaultEntries"))]
                                            )
                                        }
                                    )
                                    .applyIf(reorderEntries) {
                                        $0.highPriorityGesture(entryReorderGesture(item: item))
                                    }
                                    if index < entryItems.count - 1 {
                                        Divider()
                                            .padding(.leading, 16)
                                    }
                                }
                            }
                            Divider()
                            Button(action: addEntry) {
                                Label("新增一条", systemImage: "plus")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundColor(.blue)
                        }
                        .padding(.vertical, 4)
                        .liquidGlass(cornerRadius: 18)
                        .coordinateSpace(name: "vaultEntries")
                        .onPreferenceChange(VaultRowFramesKey.self) { entryFrames = $0 }
                    }
                }

                Text("当记性不好的时候，就会意识到记录的重要性")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 4)
            }
            .padding(20)
        }
        .onChange(of: searchText) { _, _ in reorderEntries = false }
        // 新建、新增分类、编辑：居中的液态玻璃卡片，点外面空白处关掉
        .overlay {
            GeometryReader { proxy in
                ZStack {
                    if showEditor {
                        Color.black.opacity(0.35)
                            .ignoresSafeArea()
                            .onTapGesture { showEditor = false }
                            .gesture(DragGesture().onChanged { _ in }) // 挡住卡片后面的页面滚动
                        VaultEditorView(item: editorItem, presetTag: editorPreset?.tag, presetKind: editorPreset?.kind, onClose: { showEditor = false })
                            .frame(width: proxy.size.width - 40, height: min(proxy.size.height * 0.78, 760))
                            .clipShape(RoundedRectangle(cornerRadius: 24))
                            .liquidGlass(cornerRadius: 24)
                            .shadow(color: .black.opacity(0.3), radius: 24, y: 8)
                            .transition(.scale(scale: 0.96).combined(with: .opacity))
                    }
                    if showNewCategory {
                        Color.black.opacity(0.35)
                            .ignoresSafeArea()
                            .onTapGesture { showNewCategory = false }
                            .gesture(DragGesture().onChanged { _ in }) // 挡住卡片后面的页面滚动
                        NewCategoryView(onSaved: { name in selectedTag = name }, onClose: { showNewCategory = false })
                            .frame(width: proxy.size.width - 40, height: min(proxy.size.height * 0.55, 470))
                            .clipShape(RoundedRectangle(cornerRadius: 24))
                            .liquidGlass(cornerRadius: 24)
                            .shadow(color: .black.opacity(0.3), radius: 24, y: 8)
                            .transition(.scale(scale: 0.96).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: showEditor)
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: showNewCategory)
            }
        }
        .alert("删除这个分类？", isPresented: $showDeleteCategoryConfirm) {
            Button("分类和记录一起删", role: .destructive) {
                if let tag = categoryToDelete {
                    vault.removeCategory(tag: tag)
                    if selectedTag == tag { selectedTag = nil }
                    categoryToDelete = nil
                }
            }
            Button("取消", role: .cancel) { categoryToDelete = nil }
        } message: {
            if let tag = categoryToDelete {
                Text("「\(tag)」下面所有的记录都会被删掉，删了就找不回来了。")
            }
        }
        .alert("修改分类名字", isPresented: $showRenameCategoryAlert) {
            TextField("分类名", text: $renameCategoryText)
            Button("保存") {
                if let old = renamingCategory {
                    let newName = renameCategoryText.trimmingCharacters(in: .whitespaces)
                    vault.renameCategory(oldName: old, newName: newName)
                    if selectedTag == old { selectedTag = newName }
                    renamingCategory = nil
                }
            }
            Button("取消", role: .cancel) { renamingCategory = nil }
        }
    }

    // 左边的一个分类
    private func categoryButton(_ section: VaultSection) -> some View {
        let selected = selectedSection?.tag == section.tag
        let lifted = draggingCategoryTag == section.tag
        return ZStack {
            Button(action: {
                if !reorderCategories { selectedTag = section.tag }
            }) {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(section.tag)
                            .font(.title3.weight(.bold))
                            .lineLimit(2)
                        Text("\(section.kind.rawValue) · \(section.items.count) 条")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 0)
                    if reorderCategories {
                        Image(systemName: "line.3.horizontal")
                            .foregroundColor(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .liquidGlassTint(selected ? .blue : .clear, cornerRadius: 14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(selected ? Color.blue : Color.clear, lineWidth: 1.5)
                )
                .scaleEffect(lifted ? 1.04 : 1)
                .shadow(color: lifted ? .black.opacity(0.3) : .clear, radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .offset(y: categoryDragOffset(tag: section.tag))
        }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: VaultRowFramesKey.self,
                    value: ["cat-\(section.tag)": proxy.frame(in: .named("vaultCategories"))]
                )
            }
        )
        .applyIf(!reorderCategories) {
            $0.contextMenu {
                Button("修改「\(section.tag)」的名字") {
                    renamingCategory = section.tag
                    renameCategoryText = section.tag
                    showRenameCategoryAlert = true
                }
                Button("删除「\(section.tag)」", role: .destructive) {
                    categoryToDelete = section.tag
                    showDeleteCategoryConfirm = true
                }
            }
        }
        .applyIf(reorderCategories) {
            $0.highPriorityGesture(categoryReorderGesture(tag: section.tag))
        }
    }

    // MARK: - 长按拖动排序（手动实现）
    //
    // 之前用系统 onDrag / onDrop 做分类排序，长按拖了没效果；
    // 改成自己拿手势：长按 0.3 秒震一下拿起来，手指移到哪一行
    // 就换到哪，换一个位置震一下。两边共用同一套做法。

    private func entryReorderGesture(item: VaultItem) -> some Gesture {
        let longPress = LongPressGesture(minimumDuration: 0.3)
        let drag = DragGesture(minimumDistance: 0, coordinateSpace: .named("vaultEntries"))
        return longPress.sequenced(before: drag)
            .onChanged { value in
                switch value {
                case .first(true):
                    draggingEntryID = item.id
                    haptic(.medium)
                case .second(true, let dragValue):
                    guard let dragValue = dragValue, draggingEntryID == item.id else { return }
                    draggingEntryY = dragValue.location.y
                    moveEntryDrag(item: item, toY: dragValue.location.y)
                default:
                    break
                }
            }
            .onEnded { _ in
                draggingEntryID = nil
                draggingEntryY = nil
            }
    }

    private func moveEntryDrag(item: VaultItem, toY y: CGFloat) {
        let ids = entryItems.map(\.id)
        guard let current = ids.firstIndex(of: item.id) else { return }
        let frames = ids.compactMap { entryFrames["entry-\($0)"] }.sorted { $0.minY < $1.minY }
        guard frames.count == ids.count else { return }
        let target = frames.filter { $0.midY < y }.count
        let dest = target > current ? target - 1 : target
        if dest != current {
            vault.moveItem(item, to: dest)
            haptic(.light)
        }
    }

    // 被拖的那行跟着手指走（别飞出列表上下界）
    private func entryDragOffset(item: VaultItem) -> CGFloat {
        guard draggingEntryID == item.id,
              let fingerY = draggingEntryY,
              let frame = entryFrames["entry-\(item.id)"],
              let top = entryFrames.values.map(\.minY).min(),
              let bottom = entryFrames.values.map(\.maxY).max() else { return 0 }
        let raw = fingerY - frame.midY
        return min(max(raw, top - frame.minY), bottom - frame.maxY)
    }

    private func categoryReorderGesture(tag: String) -> some Gesture {
        let longPress = LongPressGesture(minimumDuration: 0.3)
        let drag = DragGesture(minimumDistance: 0, coordinateSpace: .named("vaultCategories"))
        return longPress.sequenced(before: drag)
            .onChanged { value in
                switch value {
                case .first(true):
                    draggingCategoryTag = tag
                    haptic(.medium)
                case .second(true, let dragValue):
                    guard let dragValue = dragValue, draggingCategoryTag == tag else { return }
                    draggingCategoryY = dragValue.location.y
                    moveCategoryDrag(tag: tag, toY: dragValue.location.y)
                default:
                    break
                }
            }
            .onEnded { _ in
                draggingCategoryTag = nil
                draggingCategoryY = nil
            }
    }

    private func moveCategoryDrag(tag: String, toY y: CGFloat) {
        guard vault.categories.contains(where: { $0.name == tag }) else { return }
        let tags = visibleSections.map(\.tag)
        guard let current = tags.firstIndex(of: tag) else { return }
        let frames = tags.compactMap { categoryFrames["cat-\($0)"] }.sorted { $0.minY < $1.minY }
        guard frames.count == tags.count else { return }
        let target = frames.filter { $0.midY < y }.count
        let dest = target > current ? target - 1 : target
        if dest != current {
            vault.moveCategory(tag: tag, to: dest)
            haptic(.light)
        }
    }

    private func categoryDragOffset(tag: String) -> CGFloat {
        guard draggingCategoryTag == tag,
              let fingerY = draggingCategoryY,
              let frame = categoryFrames["cat-\(tag)"],
              let top = categoryFrames.values.map(\.minY).min(),
              let bottom = categoryFrames.values.map(\.maxY).max() else { return 0 }
        let raw = fingerY - frame.midY
        return min(max(raw, top - frame.minY), bottom - frame.maxY)
    }
}

// 震一下
private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
    UIImpactFeedbackGenerator(style: style).impactOccurred()
}

// 拖动排序用的行框：每行在自己那一列里的位置
private struct VaultRowFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

// MARK: - 液态玻璃分段选择：全部 / 账号 / 文案、账号标签 / 文案标签、移动 / 复制

private struct GlassSegmented<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                Button(action: { selection = value }) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(selection == value ? Color.blue : Color.clear, in: Capsule())
                        .foregroundColor(selection == value ? .white : .primary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .liquidGlass(cornerRadius: 19)
    }
}

// MARK: - 右边的一行记录

private struct VaultRow: View {
    let item: VaultItem
    let showTag: Bool
    let reordering: Bool
    let lifted: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: {
            if !reordering { onTap() }
        }) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    if showTag {
                        Text(item.tag)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.blue)
                    }
                    if item.hasNote {
                        Text(item.note)
                            .font(.subheadline)
                            .lineLimit(3)
                        Text(recordSummary)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    } else if item.kind == .account {
                        HStack(spacing: 4) {
                            Text("账号")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(item.account.isEmpty ? "未填" : item.account)
                                .font(.subheadline)
                                .lineLimit(1)
                        }
                        HStack(spacing: 4) {
                            Text("密码")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(VaultItem.maskedPassword(item.password))
                                .font(.subheadline)
                        }
                    } else {
                        Text(item.content.isEmpty ? "（空）" : item.content)
                            .font(.subheadline)
                            .lineLimit(3)
                    }
                }

                Spacer(minLength: 0)
                if reordering {
                    Image(systemName: "line.3.horizontal")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .padding(.top, 4)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary.opacity(0.6))
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .scaleEffect(lifted ? 1.04 : 1)
            .shadow(color: lifted ? .black.opacity(0.3) : .clear, radius: 10, y: 4)
        }
        .buttonStyle(.plain)
    }

    // 备注下面那行小字：这条到底记的是什么
    private var recordSummary: String {
        if item.kind == .account {
            return "账号：\(item.account.isEmpty ? "未填" : item.account)"
        }
        return item.content
    }
}

// MARK: - 新建一个分类：名字 + 账号 / 文案（居中卡片）

private struct NewCategoryView: View {
    @EnvironmentObject private var vault: VaultStore

    var onSaved: (String) -> Void
    var onClose: () -> Void

    @State private var name: String = ""
    @State private var kind: VaultKind = .account
    @FocusState private var nameFocused: Bool

    private var canSave: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && !vault.categories.contains(where: { $0.name == trimmed })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 卡片顶栏：关闭在左，标题居中，键盘起来时右边出「完成」
            HStack {
                Button("关闭", action: onClose)
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .liquidGlassCapsule()
                Spacer()
                Text("新增分类")
                    .font(.headline)
                Spacer()
                Button("完成") { nameFocused = false }
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .liquidGlassCapsule()
                    .opacity(nameFocused ? 1 : 0)
                    .disabled(!nameFocused)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GlassSegmented(
                        options: VaultKind.allCases.map { ($0, "\($0.rawValue)标签") },
                        selection: $kind
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        Text("分类名字")
                            .font(.headline)
                        TextField("分类，如：微信", text: $name)
                            .padding(10)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            .focused($nameFocused)
                            .submitLabel(.done)
                            .onSubmit { nameFocused = false }
                        if !vault.tags.isEmpty {
                            FlowChips(tags: vault.tags) { t in name = t }
                        }
                    }
                    .padding(12)
                    .liquidGlass(cornerRadius: 18)

                    Text("建好分类，右边的记录就可以一条条往这个分类下面加了。")
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    Button(action: {
                        let trimmed = name.trimmingCharacters(in: .whitespaces)
                        vault.addCategory(name: trimmed, kind: kind)
                        onSaved(trimmed)
                        onClose()
                    }) {
                        Text("建好分类")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(canSave ? Color.blue : Color.gray.opacity(0.5))
                            .foregroundColor(.white)
                            .cornerRadius(16)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                }
            }
        }
        .padding(20)
        .onAppear { nameFocused = true }
    }
}

// MARK: - 新建 / 编辑一条（居中卡片）

private enum VaultFocus: Hashable {
    case tag, account, password, content, note
}

private struct VaultEditorView: View {
    @EnvironmentObject private var vault: VaultStore

    let item: VaultItem?
    let presetTag: String?
    let presetKind: VaultKind?
    var onClose: () -> Void

    @State private var kind: VaultKind
    @State private var tag: String
    @State private var account: String
    @State private var password: String
    @State private var content: String
    @State private var note: String
    @State private var showPassword: Bool = false
    @State private var copiedField: String? = nil
    @State private var moveOrCopy: Int = 0 // 0 移动，1 复制
    @State private var copyFeedback: String? = nil
    @FocusState private var focusedField: VaultFocus?

    init(item: VaultItem?, presetTag: String? = nil, presetKind: VaultKind? = nil, onClose: @escaping () -> Void) {
        self.item = item
        self.presetTag = presetTag
        self.presetKind = presetKind
        self.onClose = onClose
        _kind = State(initialValue: item?.kind ?? presetKind ?? .account)
        _tag = State(initialValue: item?.tag ?? presetTag ?? "")
        _account = State(initialValue: item?.account ?? "")
        _password = State(initialValue: item?.password ?? "")
        _content = State(initialValue: item?.content ?? "")
        _note = State(initialValue: item?.note ?? "")
    }

    // 能不能存：标签必填；账号类要有账号，文案类要有内容
    private var canSave: Bool {
        guard !tag.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if kind == .account { return !account.trimmingCharacters(in: .whitespaces).isEmpty }
        return !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // 除了当前标签以外的其他分类：移动 / 复制的目标
    private var otherTags: [String] {
        vault.tags.filter { $0 != tag }
    }

    private func save() {
        let newItem = VaultItem(
            id: item?.id ?? UUID(),
            kind: kind,
            tag: tag.trimmingCharacters(in: .whitespaces),
            account: account,
            password: password,
            content: content,
            note: note,
            createdAt: item?.createdAt ?? Date()
        )
        if item == nil { vault.add(newItem) } else { vault.update(newItem) }
        onClose()
    }

    private func copy(_ value: String, field: String) {
        guard !value.isEmpty else { return }
        UIPasteboard.general.string = value
        copiedField = field
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copiedField == field { copiedField = nil }
        }
    }

    private func copyButton(_ value: String, field: String) -> some View {
        Button(action: { copy(value, field: field) }) {
            Text(copiedField == field ? "已复制" : "复制")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(copiedField == field ? .green : .blue)
        }
        .buttonStyle(.plain)
        .disabled(value.isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 卡片顶栏：关闭在左，标题居中，键盘起来时右边出「完成」
            HStack {
                Button("关闭", action: onClose)
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .liquidGlassCapsule()
                Spacer()
                Text(item == nil ? "新建" : "编辑")
                    .font(.headline)
                Spacer()
                Button("完成") { focusedField = nil }
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .liquidGlassCapsule()
                    .opacity(focusedField == nil ? 0 : 1)
                    .disabled(focusedField == nil)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let presetTag = presetTag {
                        // 从某个分类里新增：分类和类型都定好了，不用再选
                        HStack {
                            Text("分类")
                                .font(.headline)
                            Spacer()
                            Text(presetTag)
                                .font(.headline)
                        }
                        .padding(12)
                        .liquidGlass(cornerRadius: 18)
                    } else {
                        // 账号标签 / 文案标签
                        GlassSegmented(
                            options: VaultKind.allCases.map { ($0, "\($0.rawValue)标签") },
                            selection: $kind
                        )

                        // 标签卡（紧凑版）：编辑已有记录时，这里就是「移动 / 复制到其他分类」
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("标签")
                                    .font(.headline)
                                Spacer()
                                GlassSegmented(options: [(0, "移动"), (1, "复制")], selection: $moveOrCopy)
                                    .frame(width: 130)
                            }
                            TextField("标签，如：微信", text: $tag)
                                .padding(8)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                                .focused($focusedField, equals: .tag)
                                .submitLabel(.done)
                                .onSubmit { focusedField = nil }
                            if !otherTags.isEmpty {
                                FlowChips(tags: otherTags, onTap: { t in
                                    if moveOrCopy == 0 {
                                        tag = t
                                        if let cat = vault.categories.first(where: { $0.name == t }) {
                                            kind = cat.kind
                                        }
                                    } else {
                                        let copyItem = VaultItem(
                                            kind: kind,
                                            tag: t,
                                            account: account,
                                            password: password,
                                            content: content,
                                            note: note
                                        )
                                        vault.add(copyItem)
                                        let feedback = "已复制到「\(t)」"
                                        copyFeedback = feedback
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                            if copyFeedback == feedback { copyFeedback = nil }
                                        }
                                    }
                                }, onAddTag: {
                                    focusedField = .tag
                                })
                                if let feedback = copyFeedback {
                                    Text(feedback)
                                        .font(.caption)
                                        .foregroundColor(.green)
                                }
                            }
                            Text("长按标签可改名、删除。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(10)
                        .liquidGlass(cornerRadius: 18)
                    }

                    if kind == .account {
                        // 账号类：账号一行，密码一行
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Text("账号")
                                    .font(.headline)
                                    .frame(width: 44, alignment: .leading)
                                TextField("账号", text: $account)
                                    .padding(10)
                                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                                    .focused($focusedField, equals: .account)
                                    .submitLabel(.done)
                                    .onSubmit { focusedField = nil }
                                copyButton(account, field: "account")
                            }
                            HStack(spacing: 8) {
                                Text("密码")
                                    .font(.headline)
                                    .frame(width: 44, alignment: .leading)
                                Group {
                                    if showPassword {
                                        TextField("密码", text: $password)
                                    } else {
                                        SecureField("密码", text: $password)
                                    }
                                }
                                .padding(10)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                                .focused($focusedField, equals: .password)
                                .submitLabel(.done)
                                .onSubmit { focusedField = nil }
                                Button(action: { showPassword.toggle() }) {
                                    Image(systemName: showPassword ? "eye.slash" : "eye")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                                copyButton(password, field: "password")
                            }
                        }
                        .padding(12)
                        .liquidGlass(cornerRadius: 18)
                    } else {
                        // 文案类：整段内容
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("文案")
                                    .font(.headline)
                                Spacer()
                                copyButton(content, field: "content")
                            }
                            TextEditor(text: $content)
                                .frame(minHeight: 120)
                                .padding(6)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                                .focused($focusedField, equals: .content)
                        }
                        .padding(12)
                        .liquidGlass(cornerRadius: 18)
                    }

                    // 备注（可选）：填了，列表里就显示它
                    VStack(alignment: .leading, spacing: 8) {
                        Text("备注（可选）")
                            .font(.headline)
                        TextField("备注，填了列表里就显示它", text: $note)
                            .padding(10)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            .focused($focusedField, equals: .note)
                            .submitLabel(.done)
                            .onSubmit { focusedField = nil }
                    }
                    .padding(12)
                    .liquidGlass(cornerRadius: 18)

                    Button(action: save) {
                        Text(item == nil ? "保存" : "保存修改")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(canSave ? Color.blue : Color.gray.opacity(0.5))
                            .foregroundColor(.white)
                            .cornerRadius(16)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)

                    if let item = item {
                        Button(role: .destructive) {
                            vault.remove(item)
                            onClose()
                        } label: {
                            Label("删除这条", systemImage: "trash")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .liquidGlass(cornerRadius: 14)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(20)
    }
}

// MARK: - 标签快选：用过的标签排成一排，点一下填上
// 长按一个标签进编辑模式：每个标签右上角出一个 ×，点 × 删掉它；
// 点标签本身可以改名字；+ 可以再加一个。

private struct FlowChips: View {
    @EnvironmentObject private var vault: VaultStore
    let tags: [String]
    let onTap: (String) -> Void
    var onAddTag: (() -> Void)? = nil

    @State private var editingTags: Bool = false
    @State private var renamingTag: String? = nil
    @State private var renameText: String = ""
    @State private var showRenameAlert: Bool = false
    @State private var pendingDeleteTag: String? = nil
    @State private var showDeleteTagConfirm: Bool = false
    @State private var longPressConsumedAt: Date? = nil

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(tags, id: \.self) { t in
                ZStack(alignment: .topTrailing) {
                    Text(t)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                        .onTapGesture {
                            // 刚长按完松手那一下不算点按
                            if let at = longPressConsumedAt, Date().timeIntervalSince(at) < 1 {
                                longPressConsumedAt = nil
                                return
                            }
                            if editingTags {
                                renamingTag = t
                                renameText = t
                                showRenameAlert = true
                            } else {
                                onTap(t)
                            }
                        }
                        .onLongPressGesture(minimumDuration: 0.5) {
                            editingTags = true
                            longPressConsumedAt = Date()
                        }
                    if editingTags {
                        Button(action: { deleteTag(t) }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.subheadline)
                                .foregroundColor(.red)
                                .background(Color.white, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .offset(x: 6, y: -6)
                    }
                }
            }
            if editingTags {
                Text("+")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                    .onTapGesture { onAddTag?() }
                Text("完成")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.blue)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.blue.opacity(0.16), in: Capsule())
                    .onTapGesture { editingTags = false }
            }
        }
        .alert("修改标签", isPresented: $showRenameAlert) {
            TextField("标签名", text: $renameText)
            Button("保存") {
                if let old = renamingTag {
                    vault.renameCategory(oldName: old, newName: renameText)
                }
                renamingTag = nil
            }
            Button("取消", role: .cancel) { renamingTag = nil }
        }
        .alert("删除这个标签？", isPresented: $showDeleteTagConfirm) {
            Button("标签和记录一起删", role: .destructive) {
                if let t = pendingDeleteTag { vault.removeCategory(tag: t) }
                pendingDeleteTag = nil
            }
            Button("取消", role: .cancel) { pendingDeleteTag = nil }
        } message: {
            if let t = pendingDeleteTag {
                let n = vault.items.filter { $0.tag == t }.count
                Text(n > 0 ? "「\(t)」下面还有 \(n) 条记录，会一起被删掉。" : "「\(t)」下面没有记录。")
            }
        }
    }

    private func deleteTag(_ t: String) {
        let n = vault.items.filter { $0.tag == t }.count
        if n > 0 {
            pendingDeleteTag = t
            showDeleteTagConfirm = true
        } else {
            vault.removeCategory(tag: t)
        }
    }
}

// MARK: - 简单流式布局：标签 chips 一行放不下就换行

private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - 小工具：有条件才加一个修饰

private extension View {
    @ViewBuilder
    func applyIf(_ condition: Bool, transform: (Self) -> some View) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }
}
