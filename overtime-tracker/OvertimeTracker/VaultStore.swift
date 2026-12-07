import Foundation

// MARK: - 账号 / 备忘录：第三页的数据

enum VaultKind: String, Codable, CaseIterable {
    case account = "账号"
    case text = "文案"
}

// 分类：右边那列的大标题，一个分类下面挂多条记录
struct VaultCategory: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var kind: VaultKind
    var createdAt: Date

    init(id: UUID = UUID(), name: String = "", kind: VaultKind = .account, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.kind = kind
        self.createdAt = createdAt
    }
}

// 一个分类 + 它下面所有的记录
struct VaultSection: Identifiable {
    var id: String { tag }
    var tag: String
    var kind: VaultKind
    var items: [VaultItem]
}

struct VaultItem: Identifiable, Codable, Equatable {
    var id: UUID
    var kind: VaultKind
    var tag: String          // 左边标签，可自定义，如：微信、抖音、朋友圈文案
    var account: String      // 账号类才用
    var password: String     // 账号类才用
    var content: String      // 文案类才用
    var note: String         // 备注（可选）
    var createdAt: Date

    init(id: UUID = UUID(), kind: VaultKind = .account, tag: String = "", account: String = "", password: String = "", content: String = "", note: String = "", createdAt: Date = Date()) {
        self.id = id
        self.kind = kind
        self.tag = tag
        self.account = account
        self.password = password
        self.content = content
        self.note = note
        self.createdAt = createdAt
    }

    // 右边显示什么：有备注就显示备注，没备注就直接显示记录本身
    var hasNote: Bool { !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    static func maskedPassword(_ password: String) -> String {
        password.isEmpty ? "" : String(repeating: "•", count: 8)
    }
}

final class VaultStore: ObservableObject {
    @Published var items: [VaultItem] = [] {
        didSet { save() }
    }

    // 分类列表（右边那列），按建的顺序排
    @Published var categories: [VaultCategory] = [] {
        didSet { saveCategories() }
    }

    private let storageKey = "vaultItems.v1"
    private let categoriesKey = "vaultCategories.v1"

    init() {
        load()
        loadCategories()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([VaultItem].self, from: data) else {
            items = []
            return
        }
        items = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    private func loadCategories() {
        guard let data = UserDefaults.standard.data(forKey: categoriesKey),
              let decoded = try? JSONDecoder().decode([VaultCategory].self, from: data) else {
            categories = []
            return
        }
        categories = decoded
    }

    private func saveCategories() {
        if let data = try? JSONEncoder().encode(categories) {
            UserDefaults.standard.set(data, forKey: categoriesKey)
        }
    }

    // 分组：先按分类列表的顺序，没进分类列表的标签（旧数据）排在后面
    var sections: [VaultSection] {
        var result: [VaultSection] = []
        for category in categories {
            result.append(VaultSection(
                tag: category.name,
                kind: category.kind,
                items: items.filter { $0.tag == category.name }
            ))
        }
        let known = Set(categories.map { $0.name })
        var extraOrder: [String] = []
        for item in items where !known.contains(item.tag) && !extraOrder.contains(item.tag) {
            extraOrder.append(item.tag)
        }
        for tag in extraOrder {
            let tagItems = items.filter { $0.tag == tag }
            result.append(VaultSection(tag: tag, kind: tagItems.first?.kind ?? .account, items: tagItems))
        }
        return result
    }

    func addCategory(name: String, kind: VaultKind) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !categories.contains(where: { $0.name == trimmed }) else { return }
        categories.append(VaultCategory(name: trimmed, kind: kind))
    }

    // 删分类会把这个分类下面的记录一起删掉
    func removeCategory(tag: String) {
        categories.removeAll { $0.name == tag }
        items.removeAll { $0.tag == tag }
    }

    func add(_ item: VaultItem) {
        items.append(item)
        items.sort { $0.createdAt > $1.createdAt }
    }

    func update(_ item: VaultItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        }
    }

    func remove(_ item: VaultItem) {
        items.removeAll { $0.id == item.id }
    }

    // 用过的标签（按第一次出现的顺序），新建时点一下就能填上
    var tags: [String] {
        var seen: [String] = []
        for item in items where !item.tag.isEmpty && !seen.contains(item.tag) {
            seen.append(item.tag)
        }
        return seen
    }

    func filtered(kind: VaultKind?, query: String) -> [VaultItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            if let kind = kind, item.kind != kind { return false }
            if q.isEmpty { return true }
            return item.tag.localizedCaseInsensitiveContains(q)
                || item.account.localizedCaseInsensitiveContains(q)
                || item.content.localizedCaseInsensitiveContains(q)
                || item.note.localizedCaseInsensitiveContains(q)
        }
    }
}
