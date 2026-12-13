import SwiftUI
import PhotosUI
import Photos

// MARK: - 照片页：网格 + 添加

struct PhotoView: View {
    @StateObject private var store = PhotoStore()
    @State private var showPicker = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var selected: PhotoItem? = nil
    @State private var pendingDelete: PhotoItem? = nil
    @State private var importing = false
    @State private var selecting = false          // 批量删除选择模式
    @State private var checkedIDs: Set<UUID> = []
    @State private var showBatchDeleteConfirm = false

    private let columns = [GridItem(.flexible(), spacing: 10),
                           GridItem(.flexible(), spacing: 10),
                           GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(spacing: 12) {
            header
            if store.items.isEmpty {
                emptyState
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(store.items) { item in
                            thumbnail(item)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .photosPicker(isPresented: $showPicker, selection: $pickerItems,
                      maxSelectionCount: 0, matching: .images) // 0 = 不限张数，批量导入
        .onChange(of: pickerItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            importing = true
            Task {
                var firstAdded: PhotoItem? = nil
                for picked in newItems {
                    if let data = try? await picked.loadTransferable(type: Data.self) {
                        let added = await MainActor.run { store.add(data: data) }
                        if firstAdded == nil { firstAdded = added }
                    }
                }
                await MainActor.run {
                    pickerItems = []
                    importing = false
                    // 添加后自动进入图片编辑（批量导入进第一张）
                    if let firstAdded { selected = firstAdded }
                }
            }
        }
        .fullScreenCover(item: $selected) { item in
            PhotoDetailView(store: store, itemID: item.id)
        }
        .alert("删除这张照片？", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )) {
            Button("删除", role: .destructive) {
                if let item = pendingDelete { store.delete(item) }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        }
        .alert("删除选中的 \(checkedIDs.count) 张照片？", isPresented: $showBatchDeleteConfirm) {
            Button("删除", role: .destructive) {
                store.delete(ids: checkedIDs)
                checkedIDs = []
                selecting = false
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("照片")
                    .font(.title2.weight(.bold))
                Text(selecting ? "已选 \(checkedIDs.count) 张"
                     : store.items.isEmpty ? "添加照片，做成画框样式" : "共 \(store.items.count) 张，点开调节样式")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            Spacer()
            if importing {
                ProgressView()
                    .padding(.trailing, 4)
            }
            if selecting {
                Button(checkedIDs.count == store.items.count ? "取消全选" : "全选") {
                    checkedIDs = checkedIDs.count == store.items.count
                        ? [] : Set(store.items.map(\.id))
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(height: 40)
                .liquidGlassCapsule()
                .buttonStyle(.pressSpring)
                Button {
                    if !checkedIDs.isEmpty { showBatchDeleteConfirm = true }
                } label: {
                    Text("删除")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(checkedIDs.isEmpty ? .secondary : .red)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .liquidGlassCapsule()
                }
                .buttonStyle(.pressSpring)
                Button("完成") {
                    selecting = false
                    checkedIDs = []
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(height: 40)
                .liquidGlassCapsule()
                .buttonStyle(.pressSpring)
            } else {
                if !store.items.isEmpty {
                    Button("选择") { selecting = true }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .liquidGlassCapsule()
                        .buttonStyle(.pressSpring)
                }
                Button {
                    showPicker = true
                } label: {
                    Image(systemName: "plus")
                        .font(.headline.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .liquidGlassCapsule()
                }
                .buttonStyle(.pressSpring)
                .accessibilityLabel("添加照片")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44))
                .foregroundColor(.secondary)
            Text("还没有照片")
                .font(.headline)
            Text("添加一张照片，底层扩大模糊、\n本体带阴影，参数自动识别")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button {
                showPicker = true
            } label: {
                Text("添加照片")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 11)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.pressSpring)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private static func addedTimeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = Calendar.current.isDateInToday(date) ? "今天 HH:mm" : "M月d日 HH:mm"
        return f.string(from: date)
    }

    private func thumbnail(_ item: PhotoItem) -> some View {
        Button {
            if selecting {
                if checkedIDs.contains(item.id) { checkedIDs.remove(item.id) }
                else { checkedIDs.insert(item.id) }
            } else {
                selected = item
            }
        } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let img = store.image(for: item, maxPixel: 600) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.secondary.opacity(0.2)
                            .overlay(Image(systemName: "photo").foregroundColor(.secondary))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .topTrailing) {
                    if selecting {
                        Image(systemName: checkedIDs.contains(item.id)
                              ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundColor(checkedIDs.contains(item.id) ? .blue : .white)
                            .shadow(color: .black.opacity(0.4), radius: 3)
                            .padding(6)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    Text(Self.addedTimeText(item.createdAt))
                        .font(.caption2.weight(.medium))
                        .foregroundColor(.white)
                        .shadow(color: .black.opacity(0.6), radius: 3, x: 0, y: 1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.35), in: Capsule())
                        .padding(6)
                }
                .overlay {
                    if selecting && checkedIDs.contains(item.id) {
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.blue, lineWidth: 3)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.pressSpring)
        .contextMenu {
            Button(role: .destructive) {
                pendingDelete = item
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }
}

// MARK: - 合成图（壹印参考样式）：扩大模糊底 + 照片本体 + 阴影 + 两行参数
//
// 关键：整个画布就是照片本体的比例，左右各留 32（390 基准），
// 上下空隙由比例自然产生，参数插在空隙里，不额外给它增加地方。
// 第一行品牌+机型，第二行其他参数，强制单行不换行（太长自动缩小）。

struct PhotoCompositionView: View {
    let image: UIImage
    var backgroundImage: UIImage? = nil // 导出时底层用小图（反正模糊），本体用原图
    let exif: PhotoEXIF
    let settings: PhotoSettings
    let size: CGSize

    private var sf: CGFloat { size.width / 390 }

    static let sidePad: CGFloat = 32   // 左右边距（390 基准）

    private var brandLine: String? {
        var parts: [String] = []
        if settings.showBrand, let b = exif.brand { parts.append(b) }
        if settings.showModel, let m = exif.model {
            if let b = exif.brand, settings.showBrand,
               m.lowercased().hasPrefix(b.lowercased()) {
                parts = [m]
            } else {
                parts.append(m)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// 第二行片段：普通参数统一字号，自定义参数用它自己的字号
    private var paramSegments: [(key: String, text: String, fontSize: Double)] {
        var entries: [(key: String, text: String, fontSize: Double)] = []
        func add(_ key: String, _ show: Bool, _ value: String?) {
            if show, let value { entries.append((key, value, settings.paramFontSize)) }
        }
        add("focal", settings.showFocal, exif.focal)
        add("aperture", settings.showAperture, exif.aperture)
        add("shutter", settings.showShutter, exif.shutter)
        add("iso", settings.showISO, exif.iso)
        add("lens", settings.showLens, exif.lens)
        add("date", settings.showDate, exif.date)
        add("size", settings.showSize, exif.size)
        for custom in settings.customParams where custom.show && !custom.text.isEmpty {
            entries.append(("custom-\(custom.id.uuidString)", custom.text, custom.fontSize))
        }
        let order = settings.paramOrder
        entries.sort { a, b in
            (order.firstIndex(of: a.key) ?? Int.max) < (order.firstIndex(of: b.key) ?? Int.max)
        }
        return entries
    }

    private var paramAttributed: AttributedString? {
        let segs = paramSegments
        guard !segs.isEmpty else { return nil }
        var result = AttributedString()
        for (i, seg) in segs.enumerated() {
            if i > 0 { result += AttributedString(" ") }
            var part = AttributedString(seg.text)
            part.font = .system(size: CGFloat(seg.fontSize) * sf, weight: .medium)
            result += part
        }
        return result
    }

    private var hasParams: Bool { brandLine != nil || !paramSegments.isEmpty }

    private var alignment: HorizontalAlignment {
        switch settings.paramAlignment {
        case 0: return .leading
        case 2: return .trailing
        default: return .center
        }
    }

    private var frameAlignment: Alignment {
        switch settings.paramAlignment {
        case 0: return .leading
        case 2: return .trailing
        default: return .center
        }
    }

    private var paramTextColor: Color {
        (!settings.showBackground && settings.backgroundStyle == 1) ? .black : .white
    }

    @ViewBuilder
    private func paramsView() -> some View {
        VStack(alignment: alignment, spacing: 3 * sf) {
            if let brand = brandLine {
                Text(brand)
                    .font(.system(size: CGFloat(settings.brandFontSize) * sf, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.2)
            }
            if let params = paramAttributed {
                Text(params)
                    .lineLimit(1)
                    .minimumScaleFactor(0.2)
            }
        }
        .foregroundColor(paramTextColor)
        .shadow(color: .black.opacity(settings.showBackground ? 0.35 : 0),
                radius: 4 * sf, x: 0, y: 1 * sf)
    }

    var body: some View {
        let sidePad = Self.sidePad * sf
        let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
        // 上下空隙 = 左右边距按比例折算，画布和本体同比例
        let verticalTotal = 64 * sf / max(aspect, 0.01)
        let topArea: CGFloat = settings.paramPosition == 1 ? verticalTotal * 0.72
            : settings.paramPosition >= 2 ? verticalTotal / 2 : verticalTotal * 0.28
        let bottomArea: CGFloat = verticalTotal - topArea
        let availW = max(size.width - sidePad * 2, 10)
        let availH = max(size.height - topArea - bottomArea, 10)
        let photoW = min(availW, availH * aspect)
        let photoH = photoW / max(aspect, 0.01)
        let photoCenterY = topArea + availH / 2

        ZStack {
            if settings.showBackground {
                // 底层：按本体比例放大盖住画布，中心对齐本体中心
                let bgW = max(size.width, size.height * aspect) * (1 + settings.blur * sf * 4 / max(size.width, 1))
                let bgH = bgW / max(aspect, 0.01)
                Image(uiImage: backgroundImage ?? image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: bgW, height: bgH)
                    .blur(radius: settings.blur * sf)
                    .offset(y: photoCenterY - size.height / 2)
                // 四周压暗（壹印图边缘是暗的），底部再渐暗托参数字
                RadialGradient(colors: [.clear, .black.opacity(0.30)],
                               center: .center,
                               startRadius: size.width * 0.35,
                               endRadius: size.width * 0.85)
                LinearGradient(colors: [.clear, .black.opacity(0.28)],
                               startPoint: .center, endPoint: .bottom)
            } else {
                switch settings.backgroundStyle {
                case 1: Color.white
                case 2: Color.gray
                default: Color.black
                }
            }

            VStack(spacing: 0) {
                if hasParams && settings.paramPosition == 1 {
                    paramsView()
                        .frame(maxWidth: .infinity, alignment: frameAlignment)
                        .padding(.horizontal, sidePad)
                        .frame(height: topArea)
                } else {
                    Spacer(minLength: topArea)
                }

                ZStack(alignment: settings.paramPosition == 3 ? .top : .bottom) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: photoW, height: photoH)
                        .clipShape(RoundedRectangle(cornerRadius: settings.cornerRadius * sf))
                        .shadow(color: .black.opacity(settings.shadowOpacity),
                                radius: settings.shadowRadius * sf,
                                x: 0, y: settings.shadowRadius * sf * 0.35)
                    if hasParams && settings.paramPosition >= 2 {
                        paramsView()
                            .padding(.horizontal, 16 * sf)
                            .padding(.vertical, 14 * sf)
                            .frame(width: photoW, alignment: frameAlignment)
                    }
                }
                .frame(height: availH)

                if hasParams && settings.paramPosition == 0 {
                    paramsView()
                        .frame(maxWidth: .infinity, alignment: frameAlignment)
                        .padding(.horizontal, sidePad)
                        .frame(height: bottomArea)
                } else {
                    Spacer(minLength: bottomArea)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    /// 导出画布：本体按原图像素宽（画质不降低），画布与本体同比例。
    static func exportSize(image: UIImage, exif: PhotoEXIF, settings: PhotoSettings) -> CGSize {
        let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
        let pixelW = image.size.width * image.scale
        // 本体宽 = 画布宽 - 64sf，sf = 画布宽/390
        let width = pixelW / (1 - 64.0 / 390.0)
        let sf = width / 390
        // 画布和本体同比例
        let height = width / max(aspect, 0.01)
        return CGSize(width: width.rounded(), height: height.rounded())
    }
}

// MARK: - 详情：大图 + 调节面板 + 保存/分享

struct PhotoDetailView: View {
    @ObservedObject var store: PhotoStore
    let itemID: UUID
    @Environment(\.dismiss) private var dismiss

    @State private var showControls = true
    @State private var toast: String? = nil
    @State private var shareURL: URL? = nil
    @State private var showDeleteConfirm = false
    @State private var working = false
    @State private var expandedSection: String? = "style"
    @State private var showSavePreset = false
    @State private var presetName = ""
    @State private var showAddCustom = false
    @State private var customText = ""

    private var item: PhotoItem? {
        store.items.first { $0.id == itemID }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 10) {
                    topBar
                    if let item, let img = store.image(for: item, maxPixel: 2400) {
                        // 整个合成图按本体照片的比例做成一个小画框居中，
                        // 不再铺满全屏，底部调节面板不会盖住照片和参数
                        let canvas = PhotoCompositionView.exportSize(image: img, exif: item.exif,
                                                                     settings: item.settings)
                        let aspect = canvas.width / max(canvas.height, 1)
                        let availW = geo.size.width - 32
                        let availH = geo.size.height - 64 - (showControls ? 408 : 24)
                        let cardW = min(availW, max(availH, 120) * aspect)
                        let cardH = cardW / aspect
                        Spacer(minLength: 0)
                        PhotoCompositionView(image: img, exif: item.exif,
                                             settings: item.settings,
                                             size: CGSize(width: cardW, height: cardH))
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                            .shadow(color: .black.opacity(0.5), radius: 24, x: 0, y: 10)
                            .onTapGesture {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                    showControls.toggle()
                                }
                            }
                        Spacer(minLength: 0)
                    } else {
                        Spacer()
                        Text("照片不见了")
                            .foregroundColor(.white)
                        Spacer()
                    }
                    if showControls, let item {
                        controlPanel(item)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 14)

                if let toast {
                    VStack {
                        Spacer()
                        Text(toast)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            .background(Color.black.opacity(0.85))
                            .cornerRadius(24)
                            .padding(.bottom, showControls ? 420 : 36)
                    }
                    .transition(.opacity)
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { shareURL != nil },
            set: { if !$0 { shareURL = nil } }
        )) {
            if let shareURL {
                ActivityShareView(items: [shareURL])
            }
        }
        .alert("删除这张照片？", isPresented: $showDeleteConfirm) {
            Button("删除", role: .destructive) {
                if let item { store.delete(item) }
                dismiss()
            }
            Button("取消", role: .cancel) {}
        }
        .alert("添加自定义参数", isPresented: $showAddCustom) {
            TextField("比如：摄于海边", text: $customText)
            Button("添加") {
                let text = customText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty, let item {
                    store.updateSettings(id: item.id) { s in
                        s.customParams.append(CustomPhotoParam(text: text))
                    }
                }
            }
            Button("取消", role: .cancel) {}
        }
        .alert("保存为预设", isPresented: $showSavePreset) {
            TextField("预设名字", text: $presetName)
            Button("保存") {
                let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
                if let item {
                    store.addPreset(name: name.isEmpty ? "预设 \(store.presets.count + 1)" : name,
                                    settings: item.settings)
                    showToast("预设已保存")
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            circleButton("xmark", label: "关闭") { dismiss() }
            Spacer()
            circleButton(showControls ? "slider.horizontal.3" : "slider.horizontal.3",
                         label: showControls ? "收起调节" : "打开调节",
                         dimmed: !showControls) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    showControls.toggle()
                }
            }
            circleButton("square.and.arrow.down", label: "保存到相册") { saveToAlbum() }
            circleButton("square.and.arrow.up", label: "分享") { share() }
            circleButton("trash", label: "删除") { showDeleteConfirm = true }
        }
    }

    private func circleButton(_ icon: String, label: String, dimmed: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white.opacity(dimmed ? 0.55 : 1))
                .shadow(color: .black.opacity(0.35), radius: 3, x: 0, y: 1)
                .frame(width: 40, height: 40)
                .liquidGlassCapsule()
        }
        .buttonStyle(.pressSpring)
        .accessibilityLabel(label)
        .disabled(working)
    }

    // MARK: 调节面板（液态玻璃卡片，不是抽屉）

    private func controlPanel(_ item: PhotoItem) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                categoryGrid
                categorySection("style", "样式", icon: "paintpalette") {
                    sliderRow("模糊程度", value: doubleBinding(item, \.blur),
                              range: 0...60, text: "\(Int(item.settings.blur.rounded()))")
                    sliderRow("阴影大小", value: doubleBinding(item, \.shadowRadius),
                              range: 0...60, text: "\(Int(item.settings.shadowRadius.rounded()))")
                    sliderRow("阴影重度", value: doubleBinding(item, \.shadowOpacity),
                              range: 0...1, text: "\(Int((item.settings.shadowOpacity * 100).rounded()))%")
                    sliderRow("圆角大小", value: doubleBinding(item, \.cornerRadius),
                              range: 0...40, text: "\(Int(item.settings.cornerRadius.rounded()))")
                    Toggle(isOn: boolBinding(item, \.showBackground)) {
                        Text("底层图片").font(.subheadline)
                    }
                    .frame(height: 34)
                    if !item.settings.showBackground {
                        segmentedRow("底色", options: ["黑", "白", "灰"],
                                     selection: intBinding(item, \.backgroundStyle))
                    }
                }

                categorySection("params", "显示参数", icon: "textformat") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                              spacing: 8) {
                        paramChip(item, "品牌", \.showBrand, item.exif.brand)
                        paramChip(item, "机型", \.showModel, item.exif.model)
                        paramChip(item, "焦距", \.showFocal, item.exif.focal)
                        paramChip(item, "光圈", \.showAperture, item.exif.aperture)
                        paramChip(item, "快门", \.showShutter, item.exif.shutter)
                        paramChip(item, "ISO", \.showISO, item.exif.iso)
                        paramChip(item, "镜头", \.showLens, item.exif.lens)
                        paramChip(item, "拍摄时间", \.showDate, item.exif.date)
                        paramChip(item, "尺寸", \.showSize, item.exif.size)
                    }
                    HStack {
                        Text("自定义参数")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                        Button {
                            customText = ""
                            showAddCustom = true
                        } label: {
                            Label("添加", systemImage: "plus")
                                .font(.footnote.weight(.semibold))
                        }
                        .buttonStyle(.pressSpring)
                    }
                    .padding(.top, 4)
                    ForEach(item.settings.customParams) { custom in
                        HStack(spacing: 10) {
                            Button {
                                store.updateSettings(id: item.id) { s in
                                    if let i = s.customParams.firstIndex(where: { $0.id == custom.id }) {
                                        s.customParams[i].show.toggle()
                                    }
                                }
                            } label: {
                                Image(systemName: custom.show ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(custom.show ? .blue : .secondary)
                            }
                            .buttonStyle(.pressSpring)
                            Text(custom.text)
                                .font(.subheadline)
                                .lineLimit(1)
                            Spacer()
                            Button {
                                store.updateSettings(id: item.id) { s in
                                    s.customParams.removeAll { $0.id == custom.id }
                                }
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundColor(.red)
                            }
                            .buttonStyle(.pressSpring)
                        }
                        .frame(height: 30)
                        HStack(spacing: 10) {
                            Text("字号")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                                .frame(width: 36, alignment: .leading)
                            Slider(value: customFontBinding(item, custom), in: 8...40)
                            Text("\(Int(custom.fontSize.rounded()))")
                                .font(.footnote.monospacedDigit())
                                .foregroundColor(.secondary)
                                .frame(width: 28, alignment: .trailing)
                        }
                        .frame(height: 28)
                        .padding(.leading, 34)
                    }

                    // 第二行参数排序（品牌机型固定第一行）
                    Text("参数排序（第二行）")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(.secondary)
                        .padding(.top, 6)
                    ForEach(Array(orderedParamKeys(item).enumerated()), id: \.element) { idx, key in
                        HStack(spacing: 10) {
                            Text(paramKeyTitle(item, key))
                                .font(.subheadline)
                                .lineLimit(1)
                            Spacer()
                            Button {
                                moveParam(item, key: key, delta: -1)
                            } label: {
                                Image(systemName: "chevron.up")
                                    .foregroundColor(idx == 0 ? .secondary.opacity(0.4) : .blue)
                            }
                            .buttonStyle(.pressSpring)
                            .disabled(idx == 0)
                            Button {
                                moveParam(item, key: key, delta: 1)
                            } label: {
                                Image(systemName: "chevron.down")
                                    .foregroundColor(idx == orderedParamKeys(item).count - 1
                                                     ? .secondary.opacity(0.4) : .blue)
                            }
                            .buttonStyle(.pressSpring)
                            .disabled(idx == orderedParamKeys(item).count - 1)
                        }
                        .frame(height: 30)
                    }
                }

                categorySection("font", "字号", icon: "textformat.size") {
                    sliderRow("品牌机型", value: doubleBinding(item, \.brandFontSize),
                              range: 8...40, text: "\(Int(item.settings.brandFontSize.rounded()))")
                    sliderRow("其他参数", value: doubleBinding(item, \.paramFontSize),
                              range: 8...40, text: "\(Int(item.settings.paramFontSize.rounded()))")
                }

                categorySection("position", "参数位置", icon: "arrow.up.and.down.and.arrow.left.and.right") {
                    segmentedRow("位置", options: ["下方", "上方", "图内下", "图内上"],
                                 selection: intBinding(item, \.paramPosition))
                    segmentedRow("对齐", options: ["左", "中", "右"],
                                 selection: intBinding(item, \.paramAlignment))
                }

                categorySection("preset", "预设", icon: "bookmark") {
                    if store.presets.isEmpty {
                        Text("还没有预设，把当前调节存下来，下次一键套用")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    ForEach(store.presets) { preset in
                        HStack(spacing: 10) {
                            Button {
                                store.applyPreset(preset, to: item.id)
                                showToast("已套用「\(preset.name)」")
                            } label: {
                                HStack {
                                    Image(systemName: "bookmark.fill")
                                        .foregroundColor(.blue)
                                    Text(preset.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                    Spacer()
                                    Text("套用")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundColor(.blue)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.pressSpring)
                            Button {
                                store.deletePreset(id: preset.id)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundColor(.red)
                            }
                            .buttonStyle(.pressSpring)
                        }
                        .frame(height: 34)
                    }
                    Button {
                        presetName = ""
                        showSavePreset = true
                    } label: {
                        Label("保存当前为预设", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.pressSpring)
                    .padding(.top, 2)
                }

                categorySection("export", "导出", icon: "square.and.arrow.down") {
                    segmentedRow("保存画质", options: ["原画", "高", "中", "小"],
                                 selection: intBinding(item, \.exportQuality))
                    Text(["原画：原分辨率 PNG，文件最大，画质不降低",
                          "高：原分辨率 JPEG 95%，文件小很多",
                          "中：长边 2560，JPEG 80%",
                          "小：长边 1600，JPEG 70%，适合发消息"][min(max(item.settings.exportQuality, 0), 3)])
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .padding(14)
        }
        .frame(maxHeight: 392)
        .liquidGlass(cornerRadius: 24)
        .contentShape(RoundedRectangle(cornerRadius: 24))
        .onTapGesture {} // 吃掉面板上的点按，别误触发收起面板
    }

    /// 分类按钮：一行三个液态玻璃按钮，点一下展开，再点一下收起。
    private var categoryGrid: some View {
        let categories: [(key: String, title: String, icon: String)] = [
            ("style", "样式", "paintpalette"),
            ("params", "显示参数", "textformat"),
            ("font", "字号", "textformat.size"),
            ("position", "参数位置", "arrow.up.and.down.and.arrow.left.and.right"),
            ("preset", "预设", "bookmark"),
            ("export", "导出", "square.and.arrow.down")
        ]
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 8),
                                   GridItem(.flexible(), spacing: 8),
                                   GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(categories, id: \.key) { cat in
                let active = expandedSection == cat.key
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        expandedSection = active ? nil : cat.key
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: cat.icon)
                            .font(.subheadline.weight(.semibold))
                        Text(cat.title)
                            .font(.footnote.weight(.semibold))
                    }
                    .foregroundColor(active ? .white : .primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(active ? Color.blue.opacity(0.75) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 16))
                    .liquidGlass(cornerRadius: 16)
                    .contentShape(RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.pressSpring)
            }
        }
    }

    @ViewBuilder
    private func categorySection<Content: View>(_ key: String, _ title: String,
                                                icon: String,
                                                @ViewBuilder content: () -> Content) -> some View {
        if expandedSection == key {
            VStack(alignment: .leading, spacing: 6) {
                content()
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    /// 第二行全部参数 key，按当前排序（没排过的按默认顺序补后面）
    private func customFontBinding(_ item: PhotoItem, _ custom: CustomPhotoParam) -> Binding<Double> {
        Binding(
            get: {
                store.items.first { $0.id == item.id }?.settings.customParams
                    .first { $0.id == custom.id }?.fontSize ?? custom.fontSize
            },
            set: { newValue in
                store.updateSettings(id: item.id) { s in
                    if let i = s.customParams.firstIndex(where: { $0.id == custom.id }) {
                        s.customParams[i].fontSize = newValue
                    }
                }
            }
        )
    }

    private func orderedParamKeys(_ item: PhotoItem) -> [String] {
        var keys = ["focal", "aperture", "shutter", "iso", "lens", "date", "size"]
        keys += item.settings.customParams.map { "custom-\($0.id.uuidString)" }
        let order = item.settings.paramOrder
        return keys.sorted { a, b in
            (order.firstIndex(of: a) ?? Int.max) < (order.firstIndex(of: b) ?? Int.max)
        }
    }

    private func paramKeyTitle(_ item: PhotoItem, _ key: String) -> String {
        switch key {
        case "focal": return "焦距"
        case "aperture": return "光圈"
        case "shutter": return "快门"
        case "iso": return "ISO"
        case "lens": return "镜头"
        case "date": return "拍摄时间"
        case "size": return "尺寸"
        default:
            if let custom = item.settings.customParams.first(
                where: { "custom-\($0.id.uuidString)" == key }) {
                return custom.text
            }
            return key
        }
    }

    private func moveParam(_ item: PhotoItem, key: String, delta: Int) {
        var keys = orderedParamKeys(item)
        guard let idx = keys.firstIndex(of: key) else { return }
        let target = idx + delta
        guard target >= 0 && target < keys.count else { return }
        keys.swapAt(idx, target)
        store.updateSettings(id: item.id) { $0.paramOrder = keys }
    }

    private func sliderRow(_ title: String, value: Binding<Double>,
                           range: ClosedRange<Double>, text: String) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.subheadline)
                .frame(width: 64, alignment: .leading)
            Slider(value: value, in: range)
            Text(text)
                .font(.subheadline.monospacedDigit())
                .foregroundColor(.secondary)
                .frame(width: 42, alignment: .trailing)
        }
        .frame(height: 34)
    }

    private func paramChip(_ item: PhotoItem, _ title: String,
                           _ keyPath: WritableKeyPath<PhotoSettings, Bool>,
                           _ recognized: String?) -> some View {
        let on = item.settings[keyPath: keyPath]
        let available = recognized != nil
        return Button {
            store.updateSettings(id: item.id) { $0[keyPath: keyPath].toggle() }
        } label: {
            VStack(spacing: 1) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                Text(available ? recognized! : "未识别")
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .foregroundColor(available ? (on ? .white : .primary) : .secondary.opacity(0.6))
            .background(on && available ? Color.blue.opacity(0.85) : Color.primary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.pressSpring)
        .disabled(!available)
    }

    private func doubleBinding(_ item: PhotoItem,
                               _ keyPath: WritableKeyPath<PhotoSettings, Double>) -> Binding<Double> {
        Binding(
            get: { store.items.first { $0.id == item.id }?.settings[keyPath: keyPath] ?? 0 },
            set: { newValue in store.updateSettings(id: item.id) { $0[keyPath: keyPath] = newValue } }
        )
    }

    private func boolBinding(_ item: PhotoItem,
                             _ keyPath: WritableKeyPath<PhotoSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.items.first { $0.id == item.id }?.settings[keyPath: keyPath] ?? false },
            set: { newValue in store.updateSettings(id: item.id) { $0[keyPath: keyPath] = newValue } }
        )
    }

    private func intBinding(_ item: PhotoItem,
                            _ keyPath: WritableKeyPath<PhotoSettings, Int>) -> Binding<Int> {
        Binding(
            get: { store.items.first { $0.id == item.id }?.settings[keyPath: keyPath] ?? 0 },
            set: { newValue in store.updateSettings(id: item.id) { $0[keyPath: keyPath] = newValue } }
        )
    }

    private func segmentedRow(_ title: String, options: [String],
                              selection: Binding<Int>) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.subheadline)
                .frame(width: 64, alignment: .leading)
            Picker(title, selection: selection) {
                ForEach(Array(options.enumerated()), id: \.offset) { idx, name in
                    Text(name).tag(idx)
                }
            }
            .pickerStyle(.segmented)
        }
        .frame(height: 38)
    }

    // MARK: 导出

    /// 按原图分辨率导出（本体不下采样，画质不降低），底层模糊图用小图即可。
    @MainActor
    private func renderExport() -> UIImage? {
        guard let item, let img = store.fullImage(for: item) else { return nil }
        let canvas = PhotoCompositionView.exportSize(image: img, exif: item.exif, settings: item.settings)
        let bg = store.image(for: item, maxPixel: 1200)
        let view = PhotoCompositionView(image: img, backgroundImage: bg,
                                        exif: item.exif,
                                        settings: item.settings, size: canvas)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(canvas)
        return renderer.uiImage
    }

    /// 按保存画质选择编码：原画 PNG / 高 JPEG95 / 中长边2560 JPEG80 / 小长边1600 JPEG70。
    @MainActor
    private func renderExportData() -> (data: Data, ext: String)? {
        guard let item, var img = renderExport() else { return nil }
        switch item.settings.exportQuality {
        case 1:
            guard let data = img.jpegData(compressionQuality: 0.95) else { return nil }
            return (data, "jpg")
        case 2, 3:
            let maxEdge: CGFloat = item.settings.exportQuality == 2 ? 2560 : 1600
            let quality: CGFloat = item.settings.exportQuality == 2 ? 0.8 : 0.7
            let longEdge = max(img.size.width, img.size.height)
            if longEdge > maxEdge {
                let scale = maxEdge / longEdge
                let newSize = CGSize(width: (img.size.width * scale).rounded(),
                                     height: (img.size.height * scale).rounded())
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                img = UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
                    img.draw(in: CGRect(origin: .zero, size: newSize))
                }
            }
            guard let data = img.jpegData(compressionQuality: quality) else { return nil }
            return (data, "jpg")
        default:
            guard let data = img.pngData() else { return nil }
            return (data, "png")
        }
    }

    private func saveToAlbum() {
        guard !working else { return }
        working = true
        Task { @MainActor in
            defer { working = false }
            guard let exported = renderExportData() else {
                showToast("生成失败")
                return
            }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                showToast("没给相册权限，保存不了")
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, data: exported.data, options: nil)
                }
                showToast("已保存到相册")
            } catch {
                showToast("保存失败")
            }
        }
    }

    private func share() {
        guard !working else { return }
        working = true
        Task { @MainActor in
            defer { working = false }
            if let exported = renderExportData() {
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("牛马日记照片.\(exported.ext)")
                try? exported.data.write(to: url, options: .atomic)
                shareURL = url
            } else {
                showToast("生成失败")
            }
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation { toast = nil }
        }
    }
}

struct ActivityShareView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
