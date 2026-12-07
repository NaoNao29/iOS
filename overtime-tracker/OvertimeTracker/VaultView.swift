import SwiftUI

// MARK: - 第三页：账号 / 备忘录
// 布局照着用户画的那张草图：左边是标签，右边是记录文本，
// 中间一道竖线隔开，一行是一条记录。
// 左边标签分两种：账号标签 / 文案标签，标签名字随便写；
// 账号标签的右边分两行：账号一行、密码一行（密码打点）；
// 右边有备注就显示备注，没备注就直接显示记录本身。

struct VaultView: View {
    @EnvironmentObject private var vault: VaultStore
    @State private var kindFilter: Int = 0 // 0 全部，1 账号，2 文案
    @State private var showSearch: Bool = false
    @State private var searchText: String = ""
    @State private var editorItem: VaultItem? = nil
    @State private var showEditor: Bool = false

    private var selectedKind: VaultKind? {
        switch kindFilter {
        case 1: return .account
        case 2: return .text
        default: return nil
        }
    }

    private var visibleItems: [VaultItem] {
        vault.filtered(kind: selectedKind, query: searchText)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 顶栏：标题 + 搜索按钮 + 新建按钮
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("账号备忘录")
                            .font(.title2.weight(.bold))
                        Text("左边是标签，右边是记录")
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
                    Button(action: {
                        editorItem = nil
                        showEditor = true
                    }) {
                        Image(systemName: "plus")
                            .font(.headline.weight(.bold))
                            .frame(width: 38, height: 38)
                            .foregroundColor(.white)
                            .liquidGlassTint(.green, cornerRadius: 19)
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
                Picker("", selection: $kindFilter) {
                    Text("全部").tag(0)
                    Text("账号").tag(1)
                    Text("文案").tag(2)
                }
                .pickerStyle(.segmented)

                // 备忘录表格
                if visibleItems.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "note.text")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text(vault.items.isEmpty ? "还没有记录，点右上角 + 新建一条" : "没有找到匹配的记录")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                    .liquidGlass(cornerRadius: 18)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                            VaultRow(item: item) {
                                editorItem = item
                                showEditor = true
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    vault.remove(item)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                            if index < visibleItems.count - 1 {
                                Divider()
                                    .padding(.leading, 16)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .liquidGlass(cornerRadius: 18)
                }

                Text("密码只存在这台手机上，列表里永远打点；点开一条才能看、才能复制。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 4)
            }
            .padding(20)
        }
        .sheet(isPresented: $showEditor) {
            VaultEditorView(item: editorItem)
        }
    }
}

// MARK: - 表格里的一行：左边标签，竖线，右边记录

private struct VaultRow: View {
    let item: VaultItem
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 0) {
                // 左边：标签 + 类型
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.tag.isEmpty ? "未命名" : item.tag)
                        .font(.headline)
                        .lineLimit(2)
                    Text(item.kind.rawValue)
                        .font(.caption)
                        .foregroundColor(item.kind == .account ? .blue : .green)
                }
                .frame(width: 88, alignment: .leading)
                .padding(.trailing, 12)

                Divider()

                // 右边：有备注显示备注，没备注显示记录本身
                VStack(alignment: .leading, spacing: 4) {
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
                .padding(.leading, 12)

                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary.opacity(0.6))
                    .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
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

// MARK: - 新建 / 编辑一条

private enum VaultFocus: Hashable {
    case tag, account, password, content, note
}

private struct VaultEditorView: View {
    @EnvironmentObject private var vault: VaultStore
    @Environment(\.dismiss) private var dismiss

    let item: VaultItem?

    @State private var kind: VaultKind
    @State private var tag: String
    @State private var account: String
    @State private var password: String
    @State private var content: String
    @State private var note: String
    @State private var showPassword: Bool = false
    @State private var copiedField: String? = nil
    @FocusState private var focusedField: VaultFocus?

    init(item: VaultItem?) {
        self.item = item
        _kind = State(initialValue: item?.kind ?? .account)
        _tag = State(initialValue: item?.tag ?? "")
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
        dismiss()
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
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // 账号标签 / 文案标签
                    Picker("类型", selection: $kind) {
                        ForEach(VaultKind.allCases, id: \.self) { k in
                            Text("\(k.rawValue)标签").tag(k)
                        }
                    }
                    .pickerStyle(.segmented)

                    // 标签：随便写，用过的点一下就能填上
                    VStack(alignment: .leading, spacing: 8) {
                        Text("标签")
                            .font(.headline)
                        TextField("标签，如：微信", text: $tag)
                            .padding(10)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            .focused($focusedField, equals: .tag)
                        if !vault.tags.isEmpty {
                            FlowChips(tags: vault.tags) { t in tag = t }
                        }
                    }
                    .padding(12)
                    .liquidGlass(cornerRadius: 18)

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

                    // 备注（可选）：填了，列表右边就显示它
                    VStack(alignment: .leading, spacing: 8) {
                        Text("备注（可选）")
                            .font(.headline)
                        TextField("备注，填了列表里就显示它", text: $note)
                            .padding(10)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            .focused($focusedField, equals: .note)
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
                            dismiss()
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
                .padding(20)
            }
            .navigationTitle(item == nil ? "新建" : "编辑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { focusedField = nil }
                }
            }
        }
    }
}

// MARK: - 标签快选：用过的标签排成一排，点一下填上

private struct FlowChips: View {
    let tags: [String]
    let onTap: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(tags, id: \.self) { t in
                Button(action: { onTap(t) }) {
                    Text(t)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
            }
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
