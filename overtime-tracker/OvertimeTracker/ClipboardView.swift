import SwiftUI
import UniformTypeIdentifiers
import UIKit

// MARK: - 剪贴板页
//
// 打开 App / 切回前台时自动识别系统剪贴板当前内容（文本或图片），
// 存进这里。靠 changeCount 判断有没有新复制，同一份内容不重复存。
// 数据存沙盒 Documents/Clipboard/，图片存文件，元数据 clipboard.json。
// v9.57：分类卡片改紧凑单行；自动识别/清空移到顶部胶囊。
// v9.56：分类竖列在左（全部/文本/号码/图片）+ 内容在右，液态玻璃；
// 号码自动识别并去掉空格；选择多选删除；长按编辑。
// 注：iOS 剪贴板 API 不提供复制来源 App，卡片图标只能按类型显示。

struct ClipboardItem: Codable, Identifiable {
    var id: UUID = UUID()
    var kind: String            // "text" / "image"
    var text: String? = nil
    var imageFileName: String? = nil
    var createdAt: Date = Date()
    var customCategory: String? = nil   // 自定义分类名，nil=默认分类
    var note: String? = nil             // 备注

    /// 去掉空格（和中间的 -）后是不是号码：可选 + 开头、其余全数字、长度 >= 5
    var isNumber: Bool {
        guard kind == "text", let text else { return false }
        return ClipboardStore.normalizedNumber(text) != nil
    }

    /// 显示/复制用的文本：号码去掉空格，其余原样
    var displayText: String {
        guard let text else { return "" }
        return ClipboardStore.normalizedNumber(text) ?? text
    }
}

final class ClipboardStore: ObservableObject {
    static let shared = ClipboardStore()

    @Published var items: [ClipboardItem] = []
    @Published var customCategories: [String] = [] {
        didSet { UserDefaults.standard.set(customCategories, forKey: "clipboardCustomCategories") }
    }
    @Published var autoCapture: Bool {
        didSet { UserDefaults.standard.set(autoCapture, forKey: "clipboardAutoCapture") }
    }

    private let dir: URL
    private var metaURL: URL { dir.appendingPathComponent("clipboard.json") }
    private let lastCountKey = "clipboardLastChangeCount"

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = docs.appendingPathComponent("Clipboard", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // 默认允许自动粘贴识别
        if UserDefaults.standard.object(forKey: "clipboardAutoCapture") == nil {
            autoCapture = true
        } else {
            autoCapture = UserDefaults.standard.bool(forKey: "clipboardAutoCapture")
        }
        categoryOrder = UserDefaults.standard.stringArray(
            forKey: "clipboardCategoryOrder") ?? []
        customCategories = UserDefaults.standard.stringArray(
            forKey: "clipboardCustomCategories") ?? []
        load()
    }

    /// 是号码就返回去掉空格（和中间的 -）的版本，不是返回 nil。
    /// 规则：去掉空格和 - 后，可选 + 开头、其余全数字、数字长度 >= 5。
    static func normalizedNumber(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.filter { !$0.isWhitespace && $0 != "-" }
        guard !stripped.isEmpty else { return nil }
        var digits = stripped
        if digits.hasPrefix("+") { digits.removeFirst() }
        guard digits.count >= 5, digits.allSatisfy({ $0.isNumber && $0.isASCII }) else { return nil }
        return stripped
    }

    private func load() {
        guard let data = try? Data(contentsOf: metaURL),
              let decoded = try? JSONDecoder().decode([ClipboardItem].self, from: data)
        else { return }
        items = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: metaURL, options: .atomic)
        }
    }

    func imageURL(for item: ClipboardItem) -> URL? {
        guard let name = item.imageFileName else { return nil }
        return dir.appendingPathComponent(name)
    }

    /// 识别剪贴板当前内容。force=true 时不管 changeCount 变没变都读一次。
    /// 返回是否存进了新内容。
    @discardableResult
    func capture(force: Bool = false) -> Bool {
        let pasteboard = UIPasteboard.general
        let count = pasteboard.changeCount
        if !force {
            guard autoCapture else { return false }
            if count == UserDefaults.standard.integer(forKey: lastCountKey) {
                return false
            }
        }
        UserDefaults.standard.set(count, forKey: lastCountKey)

        // 图片优先（一份内容可能同时带图片和文字说明）
        // 截图复制也是复制，照常收进来，不按尺寸拦
        if pasteboard.hasImages, let image = pasteboard.image {
            return addImage(image)
        }
        if pasteboard.hasStrings, let text = pasteboard.string,
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return addText(text)
        }
        if let url = pasteboard.url {
            return addText(url.absoluteString)
        }
        return false
    }

    private func addText(_ raw: String) -> Bool {
        // 号码去掉空格再存
        let text = Self.normalizedNumber(raw) ?? raw
        if items.first?.kind == "text", items.first?.displayText == text { return false }
        items.insert(ClipboardItem(kind: "text", text: text), at: 0)
        trim()
        save()
        return true
    }

    private func addImage(_ image: UIImage) -> Bool {
        guard let data = image.jpegData(compressionQuality: 0.92)
                ?? image.pngData() else { return false }
        // 和最新一张图片字节相同就不重复存
        if let first = items.first, first.kind == "image",
           let url = imageURL(for: first),
           let old = try? Data(contentsOf: url), old == data {
            return false
        }
        let name = UUID().uuidString + ".jpg"
        do {
            try data.write(to: dir.appendingPathComponent(name), options: .atomic)
        } catch { return false }
        items.insert(ClipboardItem(kind: "image", imageFileName: name), at: 0)
        trim()
        save()
        return true
    }

    private func trim() {
        while items.count > 200 {
            let old = items.removeLast()
            if let url = imageURL(for: old) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    /// 点卡片复制回去。复制完把 changeCount 记下来，
    /// 免得下次自动识别把自己刚复制的又存一遍。
    func copyBack(_ item: ClipboardItem) {
        let pasteboard = UIPasteboard.general
        if item.kind == "image", let url = imageURL(for: item),
           let image = UIImage(contentsOfFile: url.path) {
            pasteboard.image = image
        } else if item.text != nil {
            pasteboard.string = item.displayText
        }
        UserDefaults.standard.set(pasteboard.changeCount, forKey: lastCountKey)
    }

    func delete(_ item: ClipboardItem) {
        delete(ids: [item.id])
    }

    func delete(ids: Set<UUID>) {
        for item in items where ids.contains(item.id) {
            if let url = imageURL(for: item) {
                try? FileManager.default.removeItem(at: url)
            }
        }
        items.removeAll { ids.contains($0.id) }
        save()
    }

    func updateText(id: UUID, text raw: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].text = Self.normalizedNumber(raw) ?? raw
        save()
    }

    func addCategory(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !customCategories.contains(trimmed),
              !["全部", "文本", "号码", "图片"].contains(trimmed) else { return }
        customCategories.append(trimmed)
    }

    func removeCategory(_ name: String) {
        customCategories.removeAll { $0 == name }
        for i in items.indices where items[i].customCategory == name {
            items[i].customCategory = nil
        }
        save()
    }

    func setCategory(id: UUID, category: String?) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].customCategory = category
        save()
    }

    func setNote(id: UUID, note: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        items[idx].note = trimmed.isEmpty ? nil : trimmed
        save()
    }

    @Published var categoryOrder: [String] = [] {
        didSet { UserDefaults.standard.set(categoryOrder, forKey: "clipboardCategoryOrder") }
    }

    func orderedCategories() -> [String] {
        let all = ["全部", "文本", "号码", "图片"] + customCategories
        let known = categoryOrder.filter { all.contains($0) }
        return known + all.filter { !known.contains($0) }
    }

    func moveCategory(_ name: String, before target: String) {
        guard name != target else { return }
        var order = orderedCategories()
        guard let from = order.firstIndex(of: name),
              let to = order.firstIndex(of: target) else { return }
        order.remove(at: from)
        order.insert(name, at: to)
        categoryOrder = order
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func moveItem(_ id: UUID, before targetID: UUID) {
        guard id != targetID,
              let from = items.firstIndex(where: { $0.id == id }),
              let to = items.firstIndex(where: { $0.id == targetID }) else { return }
        let item = items.remove(at: from)
        items.insert(item, at: to)
        save()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func clearAll() {
        for item in items {
            if let url = imageURL(for: item) {
                try? FileManager.default.removeItem(at: url)
            }
        }
        items = []
        save()
    }
}

struct ClipboardView: View {
    @ObservedObject private var store = ClipboardStore.shared
    @State private var category = "全部"
    @State private var toast: String? = nil
    @State private var showClearConfirm = false
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @State private var showDeleteConfirm = false
    @State private var editingItem: ClipboardItem? = nil
    @State private var noteItem: ClipboardItem? = nil
    @State private var showAddCategory = false
    @State private var openCardID: UUID? = nil
    @State private var refreshSpin = 0.0
    @State private var draggingCategory: String? = nil
    @State private var draggingItemID: UUID? = nil
    @State private var categoryDragOffset: CGFloat = 0
    @State private var categoryDragSteps = 0
    @State private var itemDragOffset: CGFloat = 0
    @State private var itemDragSteps = 0
    @State private var categoryDragBase: CGFloat = 0
    @State private var itemDragBase: CGFloat = 0
    @State private var suppressCategoryTapUntil = Date.distantPast
    @State private var cardHeights: [UUID: CGFloat] = [:]
    @State private var dragStartIndex = 0
    @State private var dragTargetIndex = 0
    @State private var catStartIndex = 0
    @State private var catTargetIndex = 0
    @State private var swipeResetToken = 0
    @State private var newCategoryName = ""
    @Environment(\.scenePhase) private var scenePhase

    private var filtered: [ClipboardItem] {
        switch category {
        case "文本": return store.items.filter { $0.kind == "text" && !$0.isNumber }
        case "号码": return store.items.filter { $0.isNumber }
        case "图片": return store.items.filter { $0.kind == "image" }
        case "全部": return store.items
        default: return store.items.filter { $0.customCategory == category }
        }
    }

    private var textCount: Int { store.items.filter { $0.kind == "text" && !$0.isNumber }.count }
    private var numberCount: Int { store.items.filter { $0.isNumber }.count }
    private var imageCount: Int { store.items.filter { $0.kind == "image" }.count }

    var body: some View {
        VStack(spacing: 12) {
            header
            topBar
            HStack(alignment: .top, spacing: 12) {
                categoryColumn
                contentArea
            }
            .padding(.horizontal, 16)
            if selecting {
                selectionBar
            }
        }
        .padding(.top, 8)
        .simultaneousGesture(
            TapGesture().onEnded {
                if openCardID != nil {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        openCardID = nil
                    }
                }
            }
        )
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .liquidGlassCapsule()
                    .padding(.bottom, 90)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.75), value: toast)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: selecting)
        .onAppear { store.capture() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.capture() }
        }
        .alert("清空剪贴板记录？", isPresented: $showClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                store.clearAll()
                selected = []
            }
        } message: {
            Text("这里存的文本和图片都会删掉，手机当前复制的内容不受影响。")
        }
        .alert("删除选中的 \(selected.count) 条？", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                store.delete(ids: selected)
                selected = []
                selecting = false
                showToast("已删除")
            }
        }
        .sheet(item: $editingItem) { item in
            ClipboardEditSheet(item: item) { newText in
                store.updateText(id: item.id, text: newText)
                showToast("已保存")
            }
        }
        .sheet(item: $noteItem) { item in
            ClipboardNoteSheet(item: item) { note in
                store.setNote(id: item.id, note: note)
                showToast("备注已保存")
            }
        }
        .alert("添加分类", isPresented: $showAddCategory) {
            TextField("分类名称", text: $newCategoryName)
            Button("取消", role: .cancel) {}
            Button("添加") {
                store.addCategory(newCategoryName)
                let name = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
                if store.customCategories.contains(name) { category = name }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("剪贴板")
                    .font(.title2.weight(.bold))
                Text("打开 App 自动识别复制的内容，点卡片复制回去")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer()
            Button {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                    selecting.toggle()
                    if !selecting { selected = [] }
                    openCardID = nil
                }
            } label: {
                Label(selecting ? "完成" : "选择", systemImage: "checkmark.circle")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.pressSpring)
            Button {
                if store.capture(force: true) {
                    showToast("已粘贴进来")
                } else {
                    showToast("剪贴板里没有新内容")
                }
            } label: {
                Label("粘贴", systemImage: "doc.on.clipboard")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.pressSpring)
        }
        .padding(.horizontal, 20)
    }

    // 顶部一行靠右：清空在左、自动识别在右（文字在开关左边）
    private var topBar: some View {
        HStack(spacing: 10) {
            Spacer()
            Button {
                withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) {
                    refreshSpin += 360
                }
                if store.capture(force: true) {
                    showToast("已刷新，有新内容")
                } else {
                    showToast("已刷新，没有新内容")
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise")
                        .rotationEffect(.degrees(refreshSpin))
                    Text("刷新")
                }
                .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.pressSpring)
            if !store.items.isEmpty {
                Button {
                    showClearConfirm = true
                } label: {
                    Label("清空", systemImage: "trash")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.red)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .liquidGlassCapsule()
                }
                .buttonStyle(.pressSpring)
            }
            HStack(spacing: 6) {
                Text("自动识别")
                    .font(.caption.weight(.semibold))
                Toggle("", isOn: $store.autoCapture)
                    .labelsHidden()
                    .scaleEffect(0.7)
                    .frame(width: 36)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .liquidGlassCapsule()
        }
        .padding(.horizontal, 20)
    }

    // 左边竖列分类（紧凑单行）+ 自定义分类 + 添加
    private var categoryColumn: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 8) {
                ForEach(store.orderedCategories(), id: \.self) { name in
                    categoryButton(name, name, categoryIcon(name), categoryCount(name))
                        .scaleEffect(1.0)
                        .shadow(color: .black.opacity(
                            draggingCategory == name ? 0.25 : 0),
                                radius: 10, y: 5)
                        .offset(y: categoryNeighborOffset(name))
                        .animation(.spring(response: 0.3, dampingFraction: 0.85),
                                   value: catTargetIndex)
                        .zIndex(draggingCategory == name ? 1 : 0)
                        .simultaneousGesture(
                            LongPressGesture(minimumDuration: 0.35)
                                .sequenced(before: DragGesture(minimumDistance: 4))
                                .onChanged { value in
                                    switch value {
                                    case .second(true, let drag):
                                        if draggingCategory == nil {
                                            draggingCategory = name
                                            let list = store.orderedCategories()
                                            catStartIndex = list.firstIndex(of: name) ?? 0
                                            catTargetIndex = catStartIndex
                                            UIImpactFeedbackGenerator(style: .medium)
                                                .impactOccurred()
                                        }
                                        guard let drag else { return }
                                        categoryDragOffset = drag.translation.height
                                        let count = store.orderedCategories().count
                                        let target = min(max(catStartIndex + Int(
                                            (drag.translation.height / 56).rounded()),
                                            0), count - 1)
                                        if target != catTargetIndex {
                                            catTargetIndex = target
                                            UIImpactFeedbackGenerator(style: .light)
                                                .impactOccurred()
                                        }
                                    default:
                                        break
                                    }
                                }
                                .onEnded { _ in
                                    let steps = catTargetIndex - catStartIndex
                                    draggingCategory = nil
                                    categoryDragOffset = 0
                                    suppressCategoryTapUntil = Date()
                                        .addingTimeInterval(0.4)
                                    if steps != 0 { moveCategorySteps(name, steps) }
                                }
                        )
                        .modifier(CategoryDeleteMenu(
                            name: name,
                            isCustom: store.customCategories.contains(name),
                            onDelete: {
                                if category == name { category = "全部" }
                                store.removeCategory(name)
                            }))
                }
                Button {
                    newCategoryName = ""
                    showAddCategory = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.subheadline.weight(.semibold))
                        Text("分类")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundColor(.secondary)
                    .frame(width: 88, height: 48)
                    .liquidGlass(cornerRadius: 12)
                }
                .buttonStyle(.pressSpring)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 5)
            .padding(.bottom, 24)
        }
        .scrollContentBackground(.hidden)
        .scrollDisabled(draggingCategory != nil)
        .frame(width: 98)
    }

    private func categoryNeighborOffset(_ name: String) -> CGFloat {
        guard let dragging = draggingCategory else { return 0 }
        if dragging == name { return categoryDragOffset }
        let list = store.orderedCategories()
        guard let idx = list.firstIndex(of: name) else { return 0 }
        if catTargetIndex > catStartIndex, idx > catStartIndex, idx <= catTargetIndex {
            return -56
        }
        if catTargetIndex < catStartIndex, idx < catStartIndex, idx >= catTargetIndex {
            return 56
        }
        return 0
    }

    private func moveCategorySteps(_ name: String, _ steps: Int) {
        let list = store.orderedCategories()
        guard let idx = list.firstIndex(of: name) else { return }
        let targetIdx = min(max(idx + steps, 0), list.count - 1)
        guard targetIdx != idx else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            store.moveCategory(name, before: list[targetIdx])
            if steps > 0, targetIdx + 1 < list.count {
                store.moveCategory(name, before: list[targetIdx + 1])
            }
        }
    }

    private func categoryIcon(_ name: String) -> String {
        switch name {
        case "全部": return "square.grid.2x2"
        case "文本": return "text.alignleft"
        case "号码": return "phone"
        case "图片": return "photo"
        default: return "folder"
        }
    }

    private func categoryCount(_ name: String) -> Int {
        switch name {
        case "全部": return store.items.count
        case "文本": return textCount
        case "号码": return numberCount
        case "图片": return imageCount
        default: return store.items.filter { $0.customCategory == name }.count
        }
    }

    private func categoryButton(_ value: String, _ title: String, _ icon: String, _ count: Int) -> some View {
        let isOn = category == value
        return Button {
            guard Date() > suppressCategoryTapUntil else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                category = value
                openCardID = nil
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text("\(count)")
                    .font(.caption)
                    .foregroundColor(isOn ? .blue.opacity(0.8) : .secondary)
            }
            .foregroundColor(isOn ? .blue : .primary)
            .frame(width: 88, height: 48)
            .modifier(CategoryGlass(isOn: isOn))
            .scaleEffect(1.0)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: isOn)
        }
        .buttonStyle(.pressSpring)
    }

    @ViewBuilder
    private var contentArea: some View {
        if filtered.isEmpty {
            emptyState
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
        } else {
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 10) {
                    ForEach(filtered) { item in
                        card(item)
                            .background(GeometryReader { geo in
                                Color.clear
                                    .onAppear { cardHeights[item.id] = geo.size.height }
                                    .onChange(of: geo.size.height) { _, h in
                                        cardHeights[item.id] = h
                                    }
                            })
                            .scaleEffect(1.0)
                            .shadow(color: .black.opacity(
                                draggingItemID == item.id ? 0.25 : 0),
                                    radius: 12, y: 6)
                            .offset(y: itemNeighborOffset(item))
                            .animation(.spring(response: 0.3, dampingFraction: 0.85),
                                       value: dragTargetIndex)
                            .zIndex(draggingItemID == item.id ? 1 : 0)
                            .simultaneousGesture(
                                LongPressGesture(minimumDuration: 0.35)
                                    .sequenced(before: DragGesture(minimumDistance: 4))
                                    .onChanged { value in
                                        switch value {
                                        case .second(true, let drag):
                                            if draggingItemID == nil {
                                                draggingItemID = item.id
                                                dragStartIndex = filtered.firstIndex(
                                                    where: { $0.id == item.id }) ?? 0
                                                dragTargetIndex = dragStartIndex
                                                UIImpactFeedbackGenerator(style: .medium)
                                                    .impactOccurred()
                                            }
                                            guard let drag else { return }
                                            itemDragOffset = drag.translation.height
                                            let target = itemTargetIndex(
                                                translation: drag.translation.height)
                                            if target != dragTargetIndex {
                                                dragTargetIndex = target
                                                UIImpactFeedbackGenerator(style: .light)
                                                    .impactOccurred()
                                            }
                                        default:
                                            break
                                        }
                                    }
                                    .onEnded { _ in
                                        let steps = dragTargetIndex - dragStartIndex
                                        draggingItemID = nil
                                        itemDragOffset = 0
                                        openCardID = nil
                                        swipeResetToken += 1
                                        if steps != 0 { moveItemSteps(item, steps) }
                                    }
                            )
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollContentBackground(.hidden)
            .scrollDisabled(draggingItemID != nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 12) {
            Button {
                if selected.count == filtered.count {
                    selected = []
                } else {
                    selected = Set(filtered.map { $0.id })
                }
            } label: {
                Text(selected.count == filtered.count && !filtered.isEmpty ? "取消全选" : "全选")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.pressSpring)
            Spacer()
            Button {
                showDeleteConfirm = true
            } label: {
                Label("删除\(selected.isEmpty ? "" : "（\(selected.count)）")", systemImage: "trash")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(selected.isEmpty ? .secondary : .red)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.pressSpring)
            .disabled(selected.isEmpty)
            Button {
                selecting = false
                selected = []
            } label: {
                Text("完成")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.pressSpring)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 6)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 44))
                .foregroundColor(.secondary)
            Text(category == "全部" ? "剪贴板是空的" : "「\(category)」里还没有内容")
                .font(.headline)
            Text("在别处复制文本或图片，再打开这个 App，\n内容会自动出现在这里。")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 16)
    }

    private func itemNeighborOffset(_ item: ClipboardItem) -> CGFloat {
        guard let dragging = draggingItemID else { return 0 }
        if dragging == item.id { return itemDragOffset }
        guard let idx = filtered.firstIndex(where: { $0.id == item.id }) else { return 0 }
        let draggedH = (cardHeights[dragging] ?? 66) + 10
        if dragTargetIndex > dragStartIndex, idx > dragStartIndex, idx <= dragTargetIndex {
            return -draggedH
        }
        if dragTargetIndex < dragStartIndex, idx < dragStartIndex, idx >= dragTargetIndex {
            return draggedH
        }
        return 0
    }

    private func itemTargetIndex(translation: CGFloat) -> Int {
        let list = filtered
        var target = dragStartIndex
        var remaining = translation
        while target + 1 < list.count {
            let step = (cardHeights[list[target + 1].id] ?? 66) + 10
            if remaining > step / 2 { remaining -= step; target += 1 } else { break }
        }
        while target > 0 {
            let step = (cardHeights[list[target - 1].id] ?? 66) + 10
            if remaining < -step / 2 { remaining += step; target -= 1 } else { break }
        }
        return target
    }

    private func moveItemSteps(_ item: ClipboardItem, _ steps: Int) {
        guard steps != 0 else { return }
        let list = filtered
        guard let idx = list.firstIndex(where: { $0.id == item.id }) else { return }
        let targetIdx = min(max(idx + steps, 0), list.count - 1)
        guard targetIdx != idx else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            store.moveItem(item.id, before: list[targetIdx].id)
            // 往下移时 moveItem 把它插到目标前面，补一位到目标后面
            if steps > 0, targetIdx + 1 < list.count {
                store.moveItem(item.id, before: list[targetIdx + 1].id)
            }
        }
    }

    private func card(_ item: ClipboardItem) -> some View {
        ClipboardCard(
            item: item,
            imageURL: store.imageURL(for: item),
            selecting: selecting,
            isSelected: selected.contains(item.id),
            timeText: timeText(item.createdAt),
            customCategories: store.customCategories,
            isOpen: openCardID == item.id,
            swipeResetToken: swipeResetToken,
            onOpenChange: { open in
                openCardID = open ? item.id : nil
            },
            onTap: {
                if selecting {
                    if selected.contains(item.id) { selected.remove(item.id) }
                    else { selected.insert(item.id) }
                } else {
                    store.copyBack(item)
                    showToast("已复制")
                }
            },
            onCopy: {
                store.copyBack(item)
                showToast("已复制")
            },
            onEdit: { editingItem = item },
            onNote: { noteItem = item },
            onMoveSteps: { steps in moveItemSteps(item, steps) },
            onSetCategory: { name in
                store.setCategory(id: item.id, category: name)
                showToast(name == nil ? "已回到默认分类" : "已移到「\(name!)」")
            },
            onAddCategory: {
                newCategoryName = ""
                showAddCategory = true
            },
            onDelete: {
                store.delete(item)
                selected.remove(item.id)
            })
    }

    private func timeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        if Calendar.current.isDateInToday(date) {
            f.dateFormat = "今天 HH:mm"
        } else if Calendar.current.isDateInYesterday(date) {
            f.dateFormat = "昨天 HH:mm"
        } else {
            f.dateFormat = "M月d日 HH:mm"
        }
        return f.string(from: date)
    }

    private func showToast(_ text: String) {
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            if toast == text { toast = nil }
        }
    }
}


/// 单张卡片：左滑露出「备注 / 删除」，长按菜单可换分类、备注
private struct ClipboardCard: View {
    let item: ClipboardItem
    let imageURL: URL?
    let selecting: Bool
    let isSelected: Bool
    let timeText: String
    let customCategories: [String]
    let isOpen: Bool
    let swipeResetToken: Int
    let onOpenChange: (Bool) -> Void
    let onTap: () -> Void
    let onCopy: () -> Void
    let onEdit: () -> Void
    let onNote: () -> Void
    let onMoveSteps: (Int) -> Void
    let onSetCategory: (String?) -> Void
    let onAddCategory: () -> Void
    let onDelete: () -> Void

    @State private var offsetX: CGFloat = 0
    @State private var copiedFlash = false
    @State private var handleOffsetY: CGFloat = 0
    @State private var handleSteps = 0
    @State private var dragStart: CGFloat = 0
    private let revealWidth: CGFloat = 128

    var body: some View {
        ZStack(alignment: .trailing) {
            // 左滑露出的按钮
            HStack(spacing: 8) {
                Button {
                    onOpenChange(false)
                    onNote()
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "note.text")
                        Text("备注").font(.caption2.weight(.semibold))
                    }
                    .foregroundColor(.white)
                    .frame(width: 56)
                    .frame(maxHeight: .infinity)
                    .background(Color.orange, in: RoundedRectangle(cornerRadius: 12))
                }
                Button {
                    onDelete()
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "trash")
                        Text("删除").font(.caption2.weight(.semibold))
                    }
                    .foregroundColor(.white)
                    .frame(width: 56)
                    .frame(maxHeight: .infinity)
                    .background(Color.red, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .opacity(offsetX < -4 ? 1 : 0)
            .onChange(of: swipeResetToken) { _, _ in
                offsetX = 0
                dragStart = 0
            }
            .onChange(of: isOpen) { _, open in
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    offsetX = open ? -revealWidth : 0
                }
                dragStart = open ? -revealWidth : 0
            }

            cardBody
                .offset(x: offsetX)
                .gesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { value in
                            guard !selecting else { return }
                            let dx = value.translation.width
                            let dy = value.translation.height
                            guard abs(dx) > abs(dy) else {
                                if offsetX != dragStart { offsetX = dragStart }
                                return
                            }
                            var raw = dragStart + dx
                            // 橡皮筋：拖过展开宽度/拖回原位右边都变钝
                            if raw < -revealWidth {
                                raw = -revealWidth + (raw + revealWidth) * 0.25
                            } else if raw > 0 {
                                raw = raw * 0.25
                            }
                            offsetX = raw
                        }
                        .onEnded { value in
                            guard !selecting else { return }
                            guard abs(value.translation.width)
                                > abs(value.translation.height) else {
                                withAnimation(.spring(response: 0.32,
                                                      dampingFraction: 0.86)) {
                                    offsetX = dragStart
                                }
                                return
                            }
                            let predicted = dragStart
                                + value.predictedEndTranslation.width
                            let target: CGFloat = predicted < -revealWidth / 2
                                ? -revealWidth : 0
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                                offsetX = target
                            }
                            dragStart = target
                            onOpenChange(target != 0)
                            if target == 0 {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                    if dragStart == 0 { offsetX = 0 }
                                }
                            }
                        }
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var cardBody: some View {
        HStack(alignment: .top, spacing: 12) {
            if selecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundColor(isSelected ? .blue : .secondary)
                    .padding(.top, 8)
            }
            VStack(spacing: 5) {
                if item.kind == "image" {
                    ClipboardThumb(url: imageURL)
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    Image(systemName: item.isNumber ? "phone.fill" : "text.alignleft")
                        .font(.title3)
                        .foregroundColor(item.isNumber ? .green : .blue)
                        .frame(width: 34, height: 34)
                        .liquidGlass(cornerRadius: 12)
                }
                if let custom = item.customCategory {
                    Text(custom)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.blue)
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.12), in: Capsule())
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                if item.kind == "image" {
                    Text("图片")
                        .font(.subheadline.weight(.semibold))
                } else {
                    Text(item.displayText)
                        .font(.subheadline)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
            if !selecting {
                Image(systemName: copiedFlash ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.subheadline)
                    .foregroundColor(copiedFlash ? .green : .secondary)
                    .scaleEffect(copiedFlash ? 1.25 : 1.0)
                    .animation(.spring(response: 0.3, dampingFraction: 0.55),
                               value: copiedFlash)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .padding(.bottom, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottomLeading) {
            if !selecting, let note = item.note, !note.isEmpty {
                Label(note, systemImage: "note.text")
                    .font(.caption)
                    .foregroundColor(.orange)
                    .lineLimit(1)
                    .padding(.leading, item.kind == "image" ? 80 : 58)
                    .padding(.bottom, 7)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !selecting {
                Text(timeText)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .fixedSize()
                    .padding(.trailing, 12)
                    .padding(.bottom, 10)
            }
        }
        .modifier(CardGlass(isSwiping: offsetX < -1))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isSelected ? Color.blue : Color.clear, lineWidth: 2)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .scaleEffect(copiedFlash ? 0.985 : 1.0)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: copiedFlash)
        .onTapGesture {
            if offsetX != 0 {
                onOpenChange(false)
            } else {
                if !selecting {
                    copiedFlash = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                        copiedFlash = false
                    }
                }
                onTap()
            }
        }
        .contextMenu {
            Button { onCopy() } label: {
                Label("复制", systemImage: "doc.on.doc")
            }
            if item.kind == "text" {
                Button { onEdit() } label: {
                    Label("编辑", systemImage: "pencil")
                }
            }
            Menu {
                Button {
                    onSetCategory(nil)
                } label: {
                    Label("默认分类", systemImage: item.customCategory == nil ? "checkmark" : "tray")
                }
                ForEach(customCategories, id: \.self) { name in
                    Button {
                        onSetCategory(name)
                    } label: {
                        Label(name, systemImage: item.customCategory == name ? "checkmark" : "folder")
                    }
                }
                Button { onAddCategory() } label: {
                    Label("新建分类…", systemImage: "plus")
                }
            } label: {
                Label("更换分类", systemImage: "folder")
            }
            Button { onNote() } label: {
                Label(item.note == nil ? "添加备注" : "修改备注", systemImage: "note.text")
            }
            Button(role: .destructive) { onDelete() } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }
}

private struct ClipboardNoteSheet: View {
    let item: ClipboardItem
    let onSave: (String) -> Void
    @State private var note: String
    @Environment(\.dismiss) private var dismiss

    init(item: ClipboardItem, onSave: @escaping (String) -> Void) {
        self.item = item
        self.onSave = onSave
        _note = State(initialValue: item.note ?? "")
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button("取消") { dismiss() }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .liquidGlassCapsule()
                    .buttonStyle(.pressSpring)
                Spacer()
                Text("备注")
                    .font(.headline)
                Spacer()
                Button("清空") {
                    note = ""
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.red)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .liquidGlassCapsule()
                .buttonStyle(.pressSpring)
                Button("保存") {
                    onSave(note)
                    dismiss()
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .liquidGlassCapsule()
                .buttonStyle(.pressSpring)
            }
            TextField("写点备注，清空保存就是删掉备注", text: $note, axis: .vertical)
                .font(.body)
                .lineLimit(3...6)
                .padding(14)
                .liquidGlass(cornerRadius: 18)
            Spacer()
        }
        .padding(20)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

/// 分类选中态：蓝色着色液态玻璃；未选中：普通液态玻璃
private struct CategoryGlass: ViewModifier {
    let isOn: Bool
    @ViewBuilder
    func body(content: Content) -> some View {
        if isOn {
            content.liquidGlassTint(.blue, cornerRadius: 12)
        } else {
            content.liquidGlass(cornerRadius: 12)
        }
    }
}

private struct ClipboardEditSheet: View {
    let item: ClipboardItem
    let onSave: (String) -> Void
    @State private var text: String
    @Environment(\.dismiss) private var dismiss

    init(item: ClipboardItem, onSave: @escaping (String) -> Void) {
        self.item = item
        self.onSave = onSave
        _text = State(initialValue: item.displayText)
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button("取消") { dismiss() }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .liquidGlassCapsule()
                    .buttonStyle(.pressSpring)
                Spacer()
                Text("编辑")
                    .font(.headline)
                Spacer()
                Button("保存") {
                    onSave(text)
                    dismiss()
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .liquidGlassCapsule()
                .buttonStyle(.pressSpring)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: 160)
                .padding(10)
                .scrollContentBackground(.hidden)
                .liquidGlass(cornerRadius: 18)
            if ClipboardStore.normalizedNumber(text) != nil {
                Text("识别为号码，保存时会自动去掉空格")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
        .padding(20)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct ClipboardThumb: View {
    let url: URL?
    @State private var image: UIImage? = nil

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.15)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .foregroundColor(.secondary)
            }
        }
        .clipped()
        .onAppear {
            guard image == nil, let url else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let loaded = UIImage(contentsOfFile: url.path)
                DispatchQueue.main.async { image = loaded }
            }
        }
    }
}


struct CategoryDropDelegate: DropDelegate {
    let target: String
    @Binding var dragging: String?
    let store: ClipboardStore

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != target else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            store.moveCategory(dragging, before: target)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

struct ItemDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var dragging: UUID?
    let store: ClipboardStore

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != targetID else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            store.moveItem(dragging, before: targetID)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}


struct CategoryDeleteMenu: ViewModifier {
    let name: String
    let isCustom: Bool
    let onDelete: () -> Void

    func body(content: Content) -> some View {
        if isCustom {
            content.contextMenu {
                Button(role: .destructive) { onDelete() } label: {
                    Label("删除分类", systemImage: "trash")
                }
            }
        } else {
            content
        }
    }
}


struct CardGlass: ViewModifier {
    let isSwiping: Bool

    func body(content: Content) -> some View {
        if isSwiping {
            content.background(.ultraThinMaterial,
                               in: RoundedRectangle(cornerRadius: 12))
        } else {
            content.liquidGlass(cornerRadius: 12)
        }
    }
}
