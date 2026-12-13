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
                for picked in newItems {
                    if let data = try? await picked.loadTransferable(type: Data.self) {
                        await MainActor.run { store.add(data: data) }
                    }
                }
                await MainActor.run {
                    pickerItems = []
                    importing = false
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
                .buttonStyle(.pressSpring)
            } else {
                if !store.items.isEmpty {
                    Button("选择") { selecting = true }
                        .font(.subheadline.weight(.semibold))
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

// MARK: - 合成图（参考图样式）：扩大模糊底 + 照片本体 + 阴影 + 参数
//
// 所有尺寸按画布宽等比缩放（以 390pt 宽为基准），
// 所以详情页预览和导出大图长得一模一样，只是分辨率不同。
// 底层图严格按本体比例放大（宽高比与本体一致），中心对齐本体中心。

struct ParamSegment: Identifiable {
    let id: String
    let text: String
    let fontSize: Double
    let bold: Bool
}

struct PhotoCompositionView: View {
    let image: UIImage
    var backgroundImage: UIImage? = nil // 导出时底层用小图（反正模糊），本体用原图
    let exif: PhotoEXIF
    let settings: PhotoSettings
    let size: CGSize

    private var sf: CGFloat { size.width / 390 }

    static func brandSegments(exif: PhotoEXIF, settings: PhotoSettings) -> [ParamSegment] {
        var segs: [ParamSegment] = []
        let brand = settings.showBrand ? exif.brand : nil
        let model = settings.showModel ? exif.model : nil
        if let brand, let model, model.lowercased().hasPrefix(brand.lowercased()) {
            // 机型已带品牌前缀就不重复品牌
            segs.append(ParamSegment(id: "model", text: model,
                                     fontSize: settings.fontSize(for: "model"), bold: true))
        } else {
            if let brand {
                segs.append(ParamSegment(id: "brand", text: brand,
                                         fontSize: settings.fontSize(for: "brand"), bold: true))
            }
            if let model {
                segs.append(ParamSegment(id: "model", text: model,
                                         fontSize: settings.fontSize(for: "model"), bold: true))
            }
        }
        return segs
    }

    static func paramSegments(exif: PhotoEXIF, settings: PhotoSettings) -> [ParamSegment] {
        var segs: [ParamSegment] = []
        func add(_ key: String, _ show: Bool, _ value: String?) {
            if show, let value {
                segs.append(ParamSegment(id: key, text: value,
                                         fontSize: settings.fontSize(for: key), bold: false))
            }
        }
        add("focal", settings.showFocal, exif.focal)
        add("aperture", settings.showAperture, exif.aperture)
        add("shutter", settings.showShutter, exif.shutter)
        add("iso", settings.showISO, exif.iso)
        add("lens", settings.showLens, exif.lens)
        add("date", settings.showDate, exif.date)
        add("size", settings.showSize, exif.size)
        for custom in settings.customParams where custom.show && !custom.text.isEmpty {
            segs.append(ParamSegment(id: "custom-\(custom.id.uuidString)", text: custom.text,
                                     fontSize: custom.fontSize, bold: false))
        }
        return segs
    }

    static func hasParams(exif: PhotoEXIF, settings: PhotoSettings) -> Bool {
        !brandSegments(exif: exif, settings: settings).isEmpty
            || !paramSegments(exif: exif, settings: settings).isEmpty
    }

    /// 参数区高度（不含与照片的间距），按最大字号估，预览和导出共用。
    static func paramsHeight(exif: PhotoEXIF, settings: PhotoSettings, sf: CGFloat) -> CGFloat {
        let brand = brandSegments(exif: exif, settings: settings)
        let params = paramSegments(exif: exif, settings: settings)
        var h: CGFloat = 0
        if let m = brand.map(\.fontSize).max() { h += CGFloat(m) * 1.35 * sf }
        if let m = params.map(\.fontSize).max() {
            if h > 0 { h += 3 * sf }
            h += CGFloat(m) * 1.35 * sf
        }
        return h
    }

    private var alignment: HorizontalAlignment {
        switch settings.paramAlignment {
        case 0: return .leading
        case 2: return .trailing
        default: return .center
        }
    }

    private var textAlignment: TextAlignment {
        switch settings.paramAlignment {
        case 0: return .leading
        case 2: return .trailing
        default: return .center
        }
    }

    private var paramTextColor: Color {
        // 不要底层且底色是白时用黑字，其余白字
        (!settings.showBackground && settings.backgroundStyle == 1) ? .black : .white
    }

    @ViewBuilder
    private func paramsView() -> some View {
        let brand = Self.brandSegments(exif: exif, settings: settings)
        let params = Self.paramSegments(exif: exif, settings: settings)
        VStack(alignment: alignment, spacing: 3 * sf) {
            if !brand.isEmpty {
                SegmentFlow(segments: brand, sf: sf, alignment: alignment)
            }
            if !params.isEmpty {
                SegmentFlow(segments: params, sf: sf, alignment: alignment)
            }
        }
        .foregroundColor(paramTextColor)
        .shadow(color: .black.opacity(settings.showBackground ? 0.35 : 0),
                radius: 4 * sf, x: 0, y: 1 * sf)
        .multilineTextAlignment(textAlignment)
    }

    var body: some View {
        let hasParams = Self.hasParams(exif: exif, settings: settings)
        let sidePad = 28 * sf
        let paramsH = Self.paramsHeight(exif: exif, settings: settings, sf: sf)
        let outside = hasParams && settings.paramPosition < 2
        let topArea: CGFloat = (outside && settings.paramPosition == 1)
            ? paramsH + 36 * sf : 36 * sf
        let bottomArea: CGFloat = (outside && settings.paramPosition == 0)
            ? paramsH + 44 * sf : 36 * sf
        let availW = max(size.width - sidePad * 2, 10)
        let availH = max(size.height - topArea - bottomArea, 10)
        let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
        let photoW = min(availW, availH * aspect)
        let photoH = photoW / max(aspect, 0.01)
        let photoCenterY = topArea + availH / 2

        ZStack {
            if settings.showBackground {
                // 底层：按本体比例放大到盖住画布，中心对齐本体中心，
                // 比例和本体完全一致，不拉伸不错位
                let bgW = max(size.width, size.height * aspect) * (1 + settings.blur * sf * 4 / max(size.width, 1))
                let bgH = bgW / max(aspect, 0.01)
                Image(uiImage: backgroundImage ?? image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: bgW, height: bgH)
                    .blur(radius: settings.blur * sf)
                    .offset(y: photoCenterY - size.height / 2)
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
                if outside && settings.paramPosition == 1 {
                    paramsView()
                        .padding(.horizontal, sidePad)
                        .padding(.top, 18 * sf)
                    Spacer(minLength: 18 * sf)
                } else {
                    Spacer(minLength: topArea)
                }

                // 照片本体：完整显示不裁切，圆角 + 四周阴影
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
                            .frame(width: photoW,
                                   alignment: settings.paramAlignment == 0 ? .leading
                                       : settings.paramAlignment == 2 ? .trailing : .center)
                    }
                }

                if outside && settings.paramPosition == 0 {
                    paramsView()
                        .padding(.horizontal, sidePad)
                        .padding(.top, 18 * sf)
                    Spacer(minLength: 20 * sf)
                } else {
                    Spacer(minLength: bottomArea)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    /// 导出画布：本体按原图像素宽（画质不降低），画布宽由此反推，
    /// 高度按本体比例 + 边距 + 参数区推导。
    static func exportSize(image: UIImage, exif: PhotoEXIF, settings: PhotoSettings) -> CGSize {
        let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
        let pixelW = image.size.width * image.scale
        // 本体宽 = 画布宽 - 56sf，sf = 画布宽/390
        let width = pixelW / (1 - 56.0 / 390.0)
        let sf = width / 390
        let hasParams = hasParams(exif: exif, settings: settings)
        let paramsH = paramsHeight(exif: exif, settings: settings, sf: sf)
        let outside = hasParams && settings.paramPosition < 2
        let topArea: CGFloat = (outside && settings.paramPosition == 1) ? paramsH + 36 * sf : 36 * sf
        let bottomArea: CGFloat = (outside && settings.paramPosition == 0) ? paramsH + 44 * sf : 36 * sf
        let photoH = pixelW / max(aspect, 0.01)
        let height = topArea + photoH + bottomArea
        return CGSize(width: width.rounded(), height: height.rounded())
    }
}

/// 参数片段流式排版：每个参数自己的字号，一行放不下自动换行。
struct SegmentFlow: View {
    let segments: [ParamSegment]
    let sf: CGFloat
    let alignment: HorizontalAlignment

    var body: some View {
        ParamFlowLayout(spacing: 8 * sf, alignment: alignment) {
            ForEach(segments) { seg in
                Text(seg.text)
                    .font(.system(size: CGFloat(seg.fontSize) * sf,
                                  weight: seg.bold ? .bold : .medium))
                    .fixedSize()
            }
        }
    }
}

struct ParamFlowLayout: Layout {
    var spacing: CGFloat = 8
    var alignment: HorizontalAlignment = .center

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW {
                widest = max(widest, x - spacing)
                x = 0
                y += rowH + spacing * 0.5
                rowH = 0
            }
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
        widest = max(widest, x - spacing)
        return CGSize(width: min(widest, maxW), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var rows: [[(LayoutSubview, CGSize)]] = [[]]
        var x: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > bounds.width {
                rows.append([])
                x = 0
            }
            rows[rows.count - 1].append((sub, s))
            x += s.width + spacing
        }
        var y = bounds.minY
        for row in rows {
            let rowW = row.reduce(0) { $0 + $1.1.width } + spacing * CGFloat(max(row.count - 1, 0))
            let rowH = row.map(\.1.height).max() ?? 0
            var rx: CGFloat
            switch alignment {
            case .leading: rx = bounds.minX
            case .trailing: rx = bounds.maxX - rowW
            default: rx = bounds.minX + (bounds.width - rowW) / 2
            }
            for (sub, s) in row {
                sub.place(at: CGPoint(x: rx, y: y + (rowH - s.height) / 2), proposal: ProposedViewSize(s))
                rx += s.width + spacing
            }
            y += rowH + spacing * 0.5
        }
    }
}

// MARK: - 详情：大图 + 调节面板 + 保存/分享

struct PhotoDetailView: View {
    @ObservedObject var store: PhotoStore
    let itemID: UUID
    @Environment(\.dismiss) private var dismiss

    @State private var showControls = true
    @State private var toast: String? = nil
    @State private var shareImage: UIImage? = nil
    @State private var showDeleteConfirm = false
    @State private var working = false
    @State private var selectedFontKey = "brand" // 当前调字号的参数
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
            get: { shareImage != nil },
            set: { if !$0 { shareImage = nil } }
        )) {
            if let shareImage {
                ActivityShareView(items: [shareImage])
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
        VStack(alignment: .leading, spacing: 6) {
            sliderRow("模糊程度", value: doubleBinding(item, \.blur),
                      range: 0...60, text: "\(Int(item.settings.blur.rounded()))")
            sliderRow("阴影大小", value: doubleBinding(item, \.shadowRadius),
                      range: 0...60, text: "\(Int(item.settings.shadowRadius.rounded()))")
            sliderRow("阴影重度", value: doubleBinding(item, \.shadowOpacity),
                      range: 0...1, text: "\(Int((item.settings.shadowOpacity * 100).rounded()))%")
            sliderRow("圆角大小", value: doubleBinding(item, \.cornerRadius),
                      range: 0...40, text: "\(Int(item.settings.cornerRadius.rounded()))")

            Divider().opacity(0.4)

            Text("显示参数")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.secondary)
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

            // 自定义参数：自己加的文字，和识别参数一起显示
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
            .padding(.top, 6)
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
            }

            Divider().opacity(0.4)

            // 每个参数单独调字号：先选参数，再拖滑杆
            Text("参数字号")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(fontKeyOptions(item), id: \.key) { option in
                        Button(option.title) { selectedFontKey = option.key }
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .foregroundColor(selectedFontKey == option.key ? .white : .primary)
                            .background(selectedFontKey == option.key
                                        ? Color.blue.opacity(0.85) : Color.primary.opacity(0.08),
                                        in: Capsule())
                            .buttonStyle(.pressSpring)
                    }
                }
            }
            sliderRow("字号", value: fontSizeBinding(item),
                      range: 8...32, text: "\(Int(fontSizeValue(item).rounded()))")

            Divider().opacity(0.4)

            // 底层图片要不要 + 不要时的底色
            Toggle(isOn: boolBinding(item, \.showBackground)) {
                Text("底层图片").font(.subheadline)
            }
            .frame(height: 34)
            if !item.settings.showBackground {
                segmentedRow("底色", options: ["黑", "白", "灰"],
                             selection: intBinding(item, \.backgroundStyle))
            }

            // 参数显示位置 + 对齐
            segmentedRow("参数位置", options: ["下方", "上方", "图内下", "图内上"],
                         selection: intBinding(item, \.paramPosition))
            segmentedRow("参数对齐", options: ["左", "中", "右"],
                         selection: intBinding(item, \.paramAlignment))
        }
        .padding(14)
        }
        .frame(maxHeight: 392)
        .liquidGlass(cornerRadius: 24)
        .contentShape(RoundedRectangle(cornerRadius: 24))
        .onTapGesture {} // 吃掉面板上的点按，别误触发收起面板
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

    private func fontKeyOptions(_ item: PhotoItem) -> [(key: String, title: String)] {
        var options: [(String, String)] = [("brand", "品牌"), ("model", "机型"),
                                           ("focal", "焦距"), ("aperture", "光圈"),
                                           ("shutter", "快门"), ("iso", "ISO"),
                                           ("lens", "镜头"), ("date", "拍摄时间"),
                                           ("size", "尺寸")]
        for custom in item.settings.customParams {
            options.append(("custom-\(custom.id.uuidString)", custom.text))
        }
        return options
    }

    private func fontSizeValue(_ item: PhotoItem) -> Double {
        if selectedFontKey.hasPrefix("custom-"),
           let custom = item.settings.customParams.first(
               where: { "custom-\($0.id.uuidString)" == selectedFontKey }) {
            return custom.fontSize
        }
        return item.settings.fontSize(for: selectedFontKey)
    }

    private func fontSizeBinding(_ item: PhotoItem) -> Binding<Double> {
        Binding(
            get: {
                guard let current = store.items.first(where: { $0.id == item.id }) else { return 13 }
                return fontSizeValue(current)
            },
            set: { newValue in
                store.updateSettings(id: item.id) { s in
                    if selectedFontKey.hasPrefix("custom-"),
                       let i = s.customParams.firstIndex(
                           where: { "custom-\($0.id.uuidString)" == selectedFontKey }) {
                        s.customParams[i].fontSize = newValue
                    } else {
                        s.fontSizes[selectedFontKey] = newValue
                    }
                }
            }
        )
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

    private func saveToAlbum() {
        guard !working else { return }
        working = true
        Task { @MainActor in
            defer { working = false }
            guard let img = renderExport(), let png = img.pngData() else {
                showToast("生成失败")
                return
            }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                showToast("没给相册权限，保存不了")
                return
            }
            do {
                // 存 PNG 数据，避免系统转 JPEG 再压一遍画质
                try await PHPhotoLibrary.shared().performChanges {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, data: png, options: nil)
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
            if let img = renderExport() {
                shareImage = img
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
