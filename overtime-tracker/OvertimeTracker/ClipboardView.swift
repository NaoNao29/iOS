import SwiftUI
import UIKit

// MARK: - 剪贴板页
//
// 打开 App / 切回前台时自动识别系统剪贴板当前内容（文本或图片），
// 存进这里。靠 changeCount 判断有没有新复制，同一份内容不重复存。
// 数据存沙盒 Documents/Clipboard/，图片存文件，元数据 clipboard.json。

struct ClipboardItem: Codable, Identifiable {
    var id: UUID = UUID()
    var kind: String            // "text" / "image"
    var text: String? = nil
    var imageFileName: String? = nil
    var createdAt: Date = Date()
}

final class ClipboardStore: ObservableObject {
    static let shared = ClipboardStore()

    @Published var items: [ClipboardItem] = []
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
        load()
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

    private func addText(_ text: String) -> Bool {
        if items.first?.kind == "text", items.first?.text == text { return false }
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
        } else if let text = item.text {
            pasteboard.string = text
        }
        UserDefaults.standard.set(pasteboard.changeCount, forKey: lastCountKey)
    }

    func delete(_ item: ClipboardItem) {
        if let url = imageURL(for: item) {
            try? FileManager.default.removeItem(at: url)
        }
        items.removeAll { $0.id == item.id }
        save()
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
    @State private var category = 0   // 0全部 1文本 2图片
    @State private var toast: String? = nil
    @State private var showClearConfirm = false
    @Environment(\.scenePhase) private var scenePhase

    private var filtered: [ClipboardItem] {
        switch category {
        case 1: return store.items.filter { $0.kind == "text" }
        case 2: return store.items.filter { $0.kind == "image" }
        default: return store.items
        }
    }

    private var textCount: Int { store.items.filter { $0.kind == "text" }.count }
    private var imageCount: Int { store.items.filter { $0.kind == "image" }.count }

    var body: some View {
        VStack(spacing: 12) {
            header
            categoryBar
            if filtered.isEmpty {
                emptyState
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 10) {
                        ForEach(filtered) { item in
                            card(item)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .padding(.top, 8)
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
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: toast)
        .onAppear { store.capture() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.capture() }
        }
        .alert("清空剪贴板记录？", isPresented: $showClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { store.clearAll() }
        } message: {
            Text("这里存的文本和图片都会删掉，手机当前复制的内容不受影响。")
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
            }
            Spacer()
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
            if !store.items.isEmpty {
                Button {
                    showClearConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.red)
                        .frame(width: 38, height: 38)
                        .liquidGlassCapsule()
                }
                .buttonStyle(.pressSpring)
            }
        }
        .padding(.horizontal, 20)
    }

    private var categoryBar: some View {
        HStack(spacing: 8) {
            categoryButton(0, "全部", store.items.count)
            categoryButton(1, "文本", textCount)
            categoryButton(2, "图片", imageCount)
            Spacer()
            Toggle("", isOn: $store.autoCapture)
                .labelsHidden()
                .scaleEffect(0.85)
            Text("自动识别")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 20)
    }

    private func categoryButton(_ value: Int, _ title: String, _ count: Int) -> some View {
        Button {
            category = value
        } label: {
            Text("\(title) \(count)")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(category == value ? .white : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    category == value
                        ? AnyShapeStyle(Color.blue)
                        : AnyShapeStyle(.ultraThinMaterial),
                    in: Capsule())
        }
        .buttonStyle(.pressSpring)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 44))
                .foregroundColor(.secondary)
            Text(category == 2 ? "还没有图片" : category == 1 ? "还没有文本" : "剪贴板是空的")
                .font(.headline)
            Text("在别处复制文本或图片，再打开这个 App，\n内容会自动出现在这里。")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 32)
    }

    private func card(_ item: ClipboardItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if item.kind == "image" {
                ClipboardThumb(url: store.imageURL(for: item))
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                Image(systemName: "text.alignleft")
                    .font(.title3)
                    .foregroundColor(.blue)
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
            VStack(alignment: .leading, spacing: 4) {
                if item.kind == "image" {
                    Text("图片")
                        .font(.subheadline.weight(.semibold))
                } else {
                    Text(item.text ?? "")
                        .font(.subheadline)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                }
                Text(timeText(item.createdAt))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "doc.on.doc")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlass(cornerRadius: 18)
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .onTapGesture {
            store.copyBack(item)
            showToast("已复制")
        }
        .contextMenu {
            Button {
                store.copyBack(item)
                showToast("已复制")
            } label: {
                Label("复制", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                store.delete(item)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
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
