import SwiftUI

// MARK: - 第三页：账号 / 备忘录
// 分成左右两边竖列排：
// 左边是分类大标题（固定在那里，一列竖着排，点一个就选中，底下 + 新增分类）；
// 右边是这个分类下面一条条的记录，竖着往下排，可以一直往下加，底下 + 新增一条。
// 新增的默认从上往下排（新的在下面）；两边都有「排序」按钮，
// 点开后直接拖把柄（≡）换位置，不用长按，被拖的那行跟着手指走，
// 换一个位置震一下。
// 新建、新增分类、编辑三个面板都是居中的液态玻璃卡片，不是抽屉；
// 面板就是内容本身那么大（顶栏 + 表单 + 边距），底下不留一点空玻璃；
// 表单不包 ScrollView、也不量高度，卡片自己贴着内容长；
// 文案输入框最多 200 高，字多了它自己在里面滑，不会把卡片撑大；
// 键盘弹出来时系统会把卡片往上顶（安全区变小，卡片在剩下的地方居中），
// 所以不用再手动往上挪——之前手动挪和系统顶重叠了，面板顶才会被顶出屏幕。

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
    // 长按一条记录：改备注 / 显示-隐藏账号
    @State private var noteEditingItem: VaultItem? = nil
    @State private var noteEditingText: String = ""
    @State private var showNoteEditAlert: Bool = false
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

    // 长按一条记录：改备注（直接改，不用进编辑面板）
    private func saveNoteEdit() {
        guard let item = noteEditingItem else { return }
        var updated = item
        updated.note = noteEditingText
        vault.update(updated)
        noteEditingItem = nil
    }

    // 长按一条记录：显示 / 隐藏账号（藏了就只显示备注）
    // 高度变化用弹簧动画带过去，别让行高一下子跳变
    private func toggleHideAccount(_ item: VaultItem) {
        var updated = item
        updated.hideAccount.toggle()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            vault.update(updated)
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
        .buttonStyle(.pressSpring)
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
                    .buttonStyle(.pressSpring)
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
                            .buttonStyle(.pressSpring)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .liquidGlass(cornerRadius: 14)
                    .transition(.move(edge: .top).combined(with: .opacity))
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
                        .buttonStyle(.pressSpring)
                    }
                    .frame(width: 128)
                    .coordinateSpace(name: "vaultCategories")
                    .onPreferenceChange(VaultRowFramesKey.self) { categoryFrames = $0 }
                    // 只按分类个数动：增删分类时卡片淡入淡出，拖动排序时个数不变，不受影响
                    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: visibleSections.count)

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
                                        VaultRow(
                                            item: item,
                                            showTag: isSearching,
                                            reordering: reorderEntries,
                                            lifted: draggingEntryID == item.id,
                                            onTap: {
                                                editorItem = item
                                                editorPreset = nil
                                                showEditor = true
                                            },
                                            onHandleDrag: { value in handleEntryDrag(item: item, value: value) },
                                            onHandleDragEnd: {
                                                draggingEntryID = nil
                                                draggingEntryY = nil
                                            }
                                        )
                                        .offset(y: entryDragOffset(item: item))
                                    }
                                    // 增删一条记录：行淡入淡出；切分类也一样
                                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                                    // 长按一条记录：系统 contextMenu，跟左边分类卡长按时一个样子
                                    // （浮起来的小卡片，里面是「修改备注」和「显示/隐藏账号」），排序模式里不长按
                                    .applyIf(!reorderEntries) {
                                        $0.contextMenu {
                                            Button("修改备注") {
                                                noteEditingItem = item
                                                noteEditingText = item.note
                                                showNoteEditAlert = true
                                            }
                                            Button(item.hideAccount ? "显示账号" : "隐藏账号") {
                                                toggleHideAccount(item)
                                            }
                                        } preview: {
                                            // 长按时浮起来的预览：必须跟原来那行一边大、一边高，
                                            // 不然就错位，原来那行的字会从白卡后面露出来（就是图里那个怪样子）。
                                            // 上一版的 maxWidth: .infinity 在预览里撑不到行的宽度，
                                            // 所以预览比行窄、还往右偏；这版直接拿行自己的框（entryFrames 里量好的）。
                                            // 底也不用磨砂了：预览里磨砂没东西可糊，会糊成死白，
                                            // 改成系统次级底色，浅色是浅灰、深色是深灰，跟着系统走。
                                            VStack(alignment: .leading, spacing: 4) {
                                                if item.hasNote {
                                                    Text(item.note)
                                                        .font(.subheadline.weight(item.hideAccount ? .bold : .regular))
                                                        .lineLimit(3)
                                                    if !item.hideAccount {
                                                        Text(item.kind == .account ? "账号：\(item.account.isEmpty ? "未填" : item.account)" : item.content)
                                                            .font(.caption)
                                                            .foregroundColor(.secondary)
                                                            .lineLimit(1)
                                                    }
                                                } else if item.kind == .account {
                                                    if !item.hideAccount {
                                                        HStack(spacing: 4) {
                                                            Text("账号")
                                                                .font(.caption)
                                                                .foregroundColor(.secondary)
                                                            Text(item.account.isEmpty ? "未填" : item.account)
                                                                .font(.subheadline)
                                                                .lineLimit(1)
                                                        }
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
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 12)
                                            .frame(
                                                width: entryFrames["entry-\(item.id)"]?.width,
                                                height: entryFrames["entry-\(item.id)"]?.height,
                                                alignment: .topLeading
                                            )
                                            // 底改成液态玻璃，跟外面那张大卡一个做法
                                            // （iOS 26+ 是真 glassEffect，老系统退回磨砂）
                                            // 再裁一刀：只改圆角数字没用，系统会把预览按药片形裁，
                                            // 必须用 clipShape 把整张卡硬裁成小圆角，不然还是个药片
                                            .liquidGlass(cornerRadius: 6)
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                        }
                                    }
                                    .background(
                                        GeometryReader { proxy in
                                            Color.clear.preference(
                                                key: VaultRowFramesKey.self,
                                                value: ["entry-\(item.id)": proxy.frame(in: .named("vaultEntries"))]
                                            )
                                        }
                                    )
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
                            .buttonStyle(.pressSpring)
                            .foregroundColor(.blue)
                        }
                        .padding(.vertical, 4)
                        .liquidGlass(cornerRadius: 18)
                        .coordinateSpace(name: "vaultEntries")
                        .onPreferenceChange(VaultRowFramesKey.self) { entryFrames = $0 }
                        // 只按条数和选中的分类动：增删、切分类时行有动画，
                        // 拖动排序时条数和分类都不变，拖拽不受影响
                        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: entryItems.count)
                        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: selectedTag)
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
                        VaultEditorView(
                            item: editorItem,
                            presetTag: editorPreset?.tag,
                            presetKind: editorPreset?.kind,
                            onSaved: { selectedTag = $0 },
                            onClose: { showEditor = false }
                        )
                        .frame(width: proxy.size.width - 40)
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                        .liquidGlass(cornerRadius: 24)
                        // 点面板本身不关：整块面板都算可点，再用一个空手势把点按吃掉，
                        // 别透到后面那层黑底的关面板手势上去
                        .contentShape(Rectangle())
                        .onTapGesture {}
                        .shadow(color: .black.opacity(0.3), radius: 24, y: 8)
                        // 面板进来：从下面滑上来 + 放大 + 淡入，出去反过来
                        .transition(.scale(scale: 0.92).combined(with: .opacity).combined(with: .offset(y: 16)))
                    }
                    if showNewCategory {
                        Color.black.opacity(0.35)
                            .ignoresSafeArea()
                            .onTapGesture { showNewCategory = false }
                            .gesture(DragGesture().onChanged { _ in }) // 挡住卡片后面的页面滚动
                        NewCategoryView(onSaved: { name in selectedTag = name }, onClose: { showNewCategory = false })
                            .frame(width: proxy.size.width - 40)
                            .clipShape(RoundedRectangle(cornerRadius: 24))
                            .liquidGlass(cornerRadius: 24)
                            // 点面板本身不关：整块面板都算可点，再用一个空手势把点按吃掉，
                            // 别透到后面那层黑底的关面板手势上去
                            .contentShape(Rectangle())
                            .onTapGesture {}
                            .shadow(color: .black.opacity(0.3), radius: 24, y: 8)
                            .transition(.scale(scale: 0.92).combined(with: .opacity).combined(with: .offset(y: 16)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: showEditor)
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: showNewCategory)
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
        .alert("修改备注", isPresented: $showNoteEditAlert) {
            TextField("备注", text: $noteEditingText)
            Button("保存") { saveNoteEdit() }
            Button("取消", role: .cancel) { noteEditingItem = nil }
        }
    }

    // 左边的一个分类：整个卡片随便点哪里都能切换，
    // 随便按哪里长按都能出菜单（之前只有文字那块有反应，
    // 是因为卡片底是透明的，只有文字算可点区域，加了 contentShape 才整块都算）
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
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                            .highPriorityGesture(categoryHandleGesture(tag: section.tag))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .contentShape(Rectangle())
                .liquidGlassTint(selected ? .blue : .clear, cornerRadius: 14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(selected ? Color.blue : Color.clear, lineWidth: 1.5)
                )
                // 选中哪个分类：蓝底和描边淡过去，不再是直接跳色
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: selected)
                .scaleEffect(lifted ? 1.04 : 1)
                .shadow(color: lifted ? .black.opacity(0.3) : .clear, radius: 10, y: 4)
            }
            .buttonStyle(.pressSpring)
            .offset(y: categoryDragOffset(tag: section.tag))
        }
        .contentShape(Rectangle())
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
        // 增删分类：卡片淡入淡出
        .transition(.scale(scale: 0.96).combined(with: .opacity))
    }

    // MARK: - 排序：直接拖把柄，不用长按
    //
    // 之前是长按 0.3 秒再拖，分类那边拖了还没效果；
    // 现在排序模式里直接抓着把柄（≡）拖就行，手指移到哪一行
    // 就换到哪，换一个位置震一下。两边共用同一套做法。

    private func handleEntryDrag(item: VaultItem, value: DragGesture.Value) {
        if draggingEntryID == nil {
            draggingEntryID = item.id
            haptic(.medium)
        }
        draggingEntryY = value.location.y
        moveEntryDrag(item: item, toY: value.location.y)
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

    private func categoryHandleGesture(tag: String) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("vaultCategories"))
            .onChanged { value in
                if draggingCategoryTag == nil {
                    draggingCategoryTag = tag
                    haptic(.medium)
                }
                draggingCategoryY = value.location.y
                moveCategoryDrag(tag: tag, toY: value.location.y)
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

// 卡片内容有多高：面板贴着内容走，量一下表单实际高度

// MARK: - 液态玻璃分段选择：全部 / 账号 / 文案、账号标签 / 文案标签、移动 / 复制

private struct GlassSegmented<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    @Namespace private var pillNamespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                Button(action: {
                    // 选中那颗蓝丸子滑过去，不是直接换一块颜色
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        selection = value
                    }
                }) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if selection == value {
                                Capsule()
                                    .fill(Color.blue)
                                    .matchedGeometryEffect(id: "pill", in: pillNamespace)
                            }
                        }
                        .foregroundColor(selection == value ? .white : .primary)
                }
                .buttonStyle(.pressSpring)
            }
        }
        .padding(3)
        .liquidGlass(cornerRadius: 19)
    }
}

// MARK: - 右边的一行记录

// MARK: - 链接识别：网址/域名自动认出来，点图标先确认再跳 Safari，防误触

private enum VaultLinkDetector {
    /// 从备注、文案、账号里找第一个网址或域名（邮箱里的域名不算）
    static func firstURL(note: String, content: String, account: String) -> URL? {
        for text in [note, content, account] {
            if let url = firstURL(in: text) { return url }
        }
        return nil
    }

    static func firstURL(in text: String) -> URL? {
        let pattern = #"(https?://[^\s]+)|((?:[A-Za-z0-9-]+\.)+(?:com|cn|net|org|io|ai|app|dev|me|top|xyz|info|co|gov|edu|tv|cc|site|online|link|cloud|tech|store|blog|news|world|life|pro|vip|fun|work|today|live|page|website|space|wiki|run|art|design|studio|digital|network|media|tools|one|club|team)(?:/[^\s]*)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            // 邮箱地址里的域名不算链接（前面是 @ 或字母数字）
            if match.range.location > 0 {
                let before = ns.substring(with: NSRange(location: match.range.location - 1, length: 1))
                if before == "@" || before.rangeOfCharacter(from: .alphanumerics) != nil {
                    continue
                }
            }
            var raw = ns.substring(with: match.range)
            while let last = raw.last, "。，、；：！？）】》\"\'".contains(last) {
                raw.removeLast()
            }
            if !raw.lowercased().hasPrefix("http") {
                raw = "https://" + raw
            }
            if let url = URL(string: raw), url.host != nil {
                return url
            }
        }
        return nil
    }
}

/// 链接图标按钮：点它弹确认框，确认才打开，编辑记录点别处不受影响
private struct VaultLinkButton: View {
    let url: URL
    @Environment(\.openURL) private var openURL
    @State private var showConfirm = false

    var body: some View {
        Button {
            showConfirm = true
        } label: {
            Image(systemName: "arrow.up.right.square.fill")
                .font(.title3)
                .foregroundColor(.blue)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressSpring)
        .alert("打开这个链接？", isPresented: $showConfirm) {
            Button("打开 Safari") { openURL(url) }
            Button("取消", role: .cancel) {}
        } message: {
            Text(url.absoluteString)
        }
    }
}

private struct VaultRow: View {
    let item: VaultItem
    let showTag: Bool
    let reordering: Bool
    let lifted: Bool
    let onTap: () -> Void
    var onHandleDrag: ((DragGesture.Value) -> Void)? = nil
    var onHandleDragEnd: (() -> Void)? = nil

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
                        // 藏账号后只剩备注这一行，字加粗
                        Text(item.note)
                            .font(.subheadline.weight(item.hideAccount ? .bold : .regular))
                            .lineLimit(3)
                        // 藏账号：只显示备注，下面那行账号小字不显示
                        // 淡入淡出 + 行高弹簧动画，别让文字一下子跳
                        if !item.hideAccount {
                            Text(recordSummary)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .transition(.opacity)
                        }
                    } else if item.kind == .account {
                        // 没备注时账号就是主内容，藏了就只剩密码那行
                        if !item.hideAccount {
                            HStack(spacing: 4) {
                                Text("账号")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Text(item.account.isEmpty ? "未填" : item.account)
                                    .font(.subheadline)
                                    .lineLimit(1)
                            }
                            .transition(.opacity)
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
                    // 排序模式：直接抓着把柄拖，不用长按
                    Image(systemName: "line.3.horizontal")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .highPriorityGesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("vaultEntries"))
                                .onChanged { value in onHandleDrag?(value) }
                                .onEnded { _ in onHandleDragEnd?() }
                        )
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
        .buttonStyle(.pressSpring)
        .overlay(alignment: .trailing) {
            if !reordering,
               let url = VaultLinkDetector.firstURL(note: item.note,
                                                    content: item.content,
                                                    account: item.account) {
                VaultLinkButton(url: url)
                    .padding(.trailing, 26)
            }
        }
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

    private func saveCategory() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        vault.addCategory(name: trimmed, kind: kind)
        onSaved(trimmed)
        onClose()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 卡片顶栏：关闭在左，标题居中，右上角「完成」就是确定（建好分类）
            ZStack {
                Text("新增分类")
                    .font(.headline)
                HStack {
                    Button("关闭", action: onClose)
                        .font(.headline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .liquidGlassCapsule()
                        .buttonStyle(.pressSpring)
                    Spacer()
                    Button("完成", action: saveCategory)
                        .font(.headline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .liquidGlassCapsule()
                        .foregroundColor(canSave ? .blue : .secondary)
                        .buttonStyle(.pressSpring)
                        .disabled(!canSave)
                }
            }

            VStack(alignment: .leading, spacing: 16) {
                GlassSegmented(
                    options: VaultKind.allCases.map { ($0, $0.rawValue) },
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
                        .onSubmit {
                            if canSave { saveCategory() } else { nameFocused = false }
                        }
                    if !vault.tags.isEmpty {
                        FlowChips(tags: vault.tags) { t in name = t }
                    }
                }
                .padding(12)
                .liquidGlass(cornerRadius: 18)

                Text("建好分类，右边的记录就可以一条条往这个分类下面加了。")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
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
    var onSaved: ((String) -> Void)? = nil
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
    @State private var showDeleteConfirm: Bool = false
    // 脚本：管理页、新建/编辑页、贴上和应用完的短暂提示
    @State private var showScriptManager: Bool = false
    @State private var showScriptEditor: Bool = false
    @State private var editingScript: VaultScript? = nil
    @State private var pasteFlash: String? = nil
    @State private var scriptFlash: String? = nil
    @FocusState private var focusedField: VaultFocus?


    init(item: VaultItem?, presetTag: String? = nil, presetKind: VaultKind? = nil, onSaved: ((String) -> Void)? = nil, onClose: @escaping () -> Void) {
        self.item = item
        self.presetTag = presetTag
        self.presetKind = presetKind
        self.onSaved = onSaved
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

    private func save() {
        let trimmedTag = tag.trimmingCharacters(in: .whitespaces)
        if let original = item, moveOrCopy == 1, trimmedTag != original.tag {
            // 复制：原记录不动，新建一条到新标签（藏账号的状态也跟着过去）
            vault.add(VaultItem(kind: kind, tag: trimmedTag, account: account, password: password, content: content, note: note, hideAccount: original.hideAccount))
        } else {
            let newItem = VaultItem(
                id: item?.id ?? UUID(),
                kind: kind,
                tag: trimmedTag,
                account: account,
                password: password,
                content: content,
                note: note,
                createdAt: item?.createdAt ?? Date(),
                hideAccount: item?.hideAccount ?? false
            )
            if item == nil { vault.add(newItem) } else { vault.update(newItem) }
        }
        onSaved?(trimmedTag)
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
        .buttonStyle(.pressSpring)
        .disabled(value.isEmpty)
    }

    // 粘贴：把剪贴板里的字贴到文案最后面（空的就是整段，有字的就续在后面）
    private func pasteContent() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            pasteFlash = "剪贴板为空"
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if pasteFlash == "剪贴板为空" { pasteFlash = nil }
            }
            return
        }
        content += text
        pasteFlash = "已粘贴"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if pasteFlash == "已粘贴" { pasteFlash = nil }
        }
    }

    // 脚本：按顺序跑一遍操作，改完文案
    private func applyScript(_ script: VaultScript) {
        content = script.apply(to: content)
        scriptFlash = "已应用"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if scriptFlash == "已应用" { scriptFlash = nil }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 卡片顶栏：关闭在左，标题居中，右上角「完成」就是确定（代替保存），
            // 删除也在右上角，删除在最右，完成在删除左边
            ZStack {
                Text(item == nil ? "新建" : "编辑")
                    .font(.headline)
                HStack {
                    Button("关闭", action: onClose)
                        .font(.headline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .liquidGlassCapsule()
                        .buttonStyle(.pressSpring)
                    Spacer()
                    if item != nil {
                        Button(action: { showDeleteConfirm = true }) {
                            Image(systemName: "trash")
                                .font(.headline)
                                .foregroundColor(.red)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .liquidGlassCapsule()
                        }
                        .buttonStyle(.pressSpring)
                    }
                    Button("完成", action: save)
                        .font(.headline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .liquidGlassCapsule()
                        .foregroundColor(canSave ? .blue : .secondary)
                        .buttonStyle(.pressSpring)
                        .disabled(!canSave)
                }
            }

            VStack(alignment: .leading, spacing: 16) {
                if let presetTag = presetTag {
                    // 从某个分类里新增：分类定好了，类型可以自己选
                    // （账号分类里也能加文案，文案分类里也能加账号）
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("分类")
                                .font(.headline)
                            Spacer()
                            Text(presetTag)
                                .font(.headline)
                        }
                        GlassSegmented(
                            options: VaultKind.allCases.map { ($0, $0.rawValue) },
                            selection: $kind
                        )
                    }
                    .padding(12)
                    .liquidGlass(cornerRadius: 18)
                } else {
                    // 账号标签 / 文案标签
                    GlassSegmented(
                        options: VaultKind.allCases.map { ($0, $0.rawValue) },
                        selection: $kind
                    )

                    // 标签卡（一行分两半）：左半选现有的标签分类，
                    // 右半自己输入，没有就新建；下面那排 chips 和提示去掉了，
                    // 卡片就矮了
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("标签")
                                .font(.headline)
                            Spacer()
                            if item != nil {
                                GlassSegmented(options: [(0, "移动"), (1, "复制")], selection: $moveOrCopy)
                                    .frame(width: 130)
                            }
                        }
                        HStack(spacing: 8) {
                            if !vault.tags.isEmpty {
                                Menu {
                                    ForEach(vault.tags, id: \.self) { t in
                                        Button(t) {
                                            // 只换分类，不强改类型：分类里两种记录都能放
                                            tag = t
                                        }
                                    }
                                } label: {
                                    HStack {
                                        Text(tag.isEmpty ? "选已有标签" : tag)
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(8)
                                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            TextField("输入新标签", text: $tag)
                                .padding(8)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                                .focused($focusedField, equals: .tag)
                                .submitLabel(.done)
                                .onSubmit { focusedField = nil }
                                .frame(maxWidth: .infinity)
                        }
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
                            PasswordField(text: $password, isSecure: !showPassword, onReturn: { focusedField = nil })
                                .frame(height: 24)
                                .padding(10)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            Button(action: { showPassword.toggle() }) {
                                Image(systemName: showPassword ? "eye.slash" : "eye")
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.pressSpring)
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
                            // 脚本在复制左边，粘贴在复制右边
                            Menu {
                                ForEach(vault.scripts) { script in
                                    Button(script.name) { applyScript(script) }
                                }
                                if !vault.scripts.isEmpty { Divider() }
                                Button("新建脚本…") {
                                    editingScript = nil
                                    showScriptEditor = true
                                }
                                Button("管理脚本…") { showScriptManager = true }
                            } label: {
                                Text(scriptFlash ?? "脚本")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(scriptFlash == nil ? .blue : .green)
                            }
                            .buttonStyle(.pressSpring)
                            copyButton(content, field: "content")
                            Button(action: pasteContent) {
                                Text(pasteFlash ?? "粘贴")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(pasteFlash == "已粘贴" ? .green : .blue)
                            }
                            .buttonStyle(.pressSpring)
                        }
                        // 输入框：淡底 + 圆角，看得清往哪输（跟账号、密码、备注那几个框一个样式）
                        // 定高 60：这张文案卡就跟账号那张卡一边高了，
                        // 账号标签和文案标签切换时面板不用拉伸，也更统一；
                        // 字多了在 60 里面滑
                        TextEditor(text: $content)
                            .scrollContentBackground(.hidden)
                            .frame(height: 60)
                            .padding(10)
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

                if let url = VaultLinkDetector.firstURL(note: note, content: content, account: account) {
                    HStack(spacing: 8) {
                        Image(systemName: "link")
                            .foregroundColor(.blue)
                        Text(url.absoluteString)
                            .font(.subheadline)
                            .foregroundColor(.blue)
                            .lineLimit(1)
                        Spacer()
                        VaultLinkButton(url: url)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .liquidGlass(cornerRadius: 18)
                }
            }
        }
        .padding(20)
        .alert("删除这条记录？", isPresented: $showDeleteConfirm) {
            Button("删除", role: .destructive) {
                if let item = item { vault.remove(item) }
                onClose()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删了就找不回来了。")
        }
        .sheet(isPresented: $showScriptManager) {
            ScriptManagerView { showScriptManager = false }
        }
        .sheet(isPresented: $showScriptEditor) {
            NavigationStack {
                ScriptEditorView(script: editingScript)
            }
        }
    }
}

// MARK: - 脚本：管理页 + 新建/编辑页
//
// 脚本就是几项操作拼起来（去空格、去换行、只留数字……），点一下按顺序跑一遍；
// 第一次用会先放一个「去空格」当例子，之后删了就不再补。

private struct ScriptManagerView: View {
    @EnvironmentObject private var vault: VaultStore
    var onClose: () -> Void

    var body: some View {
        NavigationStack {
            List {
                if vault.scripts.isEmpty {
                    Text("还没有脚本，点下面新建一个。")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(vault.scripts) { script in
                        NavigationLink {
                            ScriptEditorView(script: script)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(script.name)
                                    .font(.headline)
                                Text(script.operations.map(\.rawValue).joined(separator: "、"))
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .onDelete { indexSet in
                        for i in indexSet { vault.removeScript(vault.scripts[i]) }
                    }
                }
                NavigationLink {
                    ScriptEditorView(script: nil)
                } label: {
                    Label("新建脚本", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.blue)
                }
            }
            .navigationTitle("管理脚本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { onClose() }
                }
            }
        }
    }
}

private struct ScriptEditorView: View {
    @EnvironmentObject private var vault: VaultStore
    @Environment(\.dismiss) private var dismiss
    let script: VaultScript? // nil 就是新建

    @State private var name: String
    @State private var selected: Set<ScriptOperation>

    init(script: VaultScript?) {
        self.script = script
        _name = State(initialValue: script?.name ?? "")
        _selected = State(initialValue: Set(script?.operations ?? []))
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !selected.isEmpty
    }

    var body: some View {
        Form {
            Section("名字") {
                TextField("脚本名字，如：去空格", text: $name)
            }
            Section("操作（按这个顺序跑一遍）") {
                ForEach(ScriptOperation.allCases, id: \.self) { op in
                    Button(action: {
                        if selected.contains(op) { selected.remove(op) } else { selected.insert(op) }
                    }) {
                        HStack {
                            Text(op.rawValue)
                            Spacer()
                            Image(systemName: selected.contains(op) ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(selected.contains(op) ? .blue : Color.secondary.opacity(0.4))
                        }
                    }
                    .buttonStyle(.pressSpring)
                }
            }
            if script != nil {
                Section {
                    Button("删除这个脚本", role: .destructive) {
                        if let s = script { vault.removeScript(s) }
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(script == nil ? "新建脚本" : "编辑脚本")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    let trimmed = name.trimmingCharacters(in: .whitespaces)
                    let ops = ScriptOperation.allCases.filter { selected.contains($0) }
                    if let s = script {
                        vault.updateScript(VaultScript(id: s.id, name: trimmed, operations: ops, createdAt: s.createdAt))
                    } else {
                        vault.addScript(VaultScript(name: trimmed, operations: ops))
                    }
                    dismiss()
                }
                .disabled(!canSave)
            }
        }
    }
}

// MARK: - 密码框：用 UITextField 包一层
//
// 之前用 SwiftUI 的 SecureField / TextField 来回换，点眼睛时
// 整个输入框被换掉，又丢焦点又跳高度；现在只换 isSecureTextEntry，
// 同一个框、同一个焦点、高度不动。

private struct PasswordField: UIViewRepresentable {
    @Binding var text: String
    var isSecure: Bool
    var onReturn: () -> Void

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.placeholder = "密码"
        field.isSecureTextEntry = isSecure
        field.font = UIFont.preferredFont(forTextStyle: .body)
        field.textColor = .label
        field.tintColor = .systemBlue
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.textContentType = .password
        field.returnKeyType = .done
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.textChanged(_:)), for: .editingChanged)
        return field
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        if uiView.text != text { uiView.text = text }
        if uiView.isSecureTextEntry != isSecure {
            // 切换可见性：先记下焦点，改完再恢复，文字重设一遍才会刷新显示
            let wasFirstResponder = uiView.isFirstResponder
            uiView.isSecureTextEntry = isSecure
            uiView.text = ""
            uiView.text = text
            if wasFirstResponder { uiView.becomeFirstResponder() }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onReturn: onReturn)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>
        var onReturn: () -> Void

        init(text: Binding<String>, onReturn: @escaping () -> Void) {
            self.text = text
            self.onReturn = onReturn
        }

        @objc func textChanged(_ sender: UITextField) {
            text.wrappedValue = sender.text ?? ""
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            onReturn()
            textField.resignFirstResponder()
            return true
        }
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
                        .buttonStyle(.pressSpring)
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
