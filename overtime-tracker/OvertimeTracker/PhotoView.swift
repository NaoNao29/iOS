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
                      maxSelectionCount: 20, matching: .images)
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
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("照片")
                    .font(.title2.weight(.bold))
                Text(store.items.isEmpty ? "添加照片，做成画框样式" : "共 \(store.items.count) 张，点开调节样式")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            Spacer()
            if importing {
                ProgressView()
                    .padding(.trailing, 4)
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
            selected = item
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

// MARK: - 合成图（参考图样式）：扩大模糊底 + 照片本体 + 阴影 + 底部参数
//
// 所有尺寸按画布宽等比缩放（以 390pt 宽为基准），
// 所以详情页预览和导出大图长得一模一样，只是分辨率不同。

struct PhotoCompositionView: View {
    let image: UIImage
    let exif: PhotoEXIF
    let settings: PhotoSettings
    let size: CGSize

    private var sf: CGFloat { size.width / 390 }

    private var brandLine: String? {
        var parts: [String] = []
        if settings.showBrand, let b = exif.brand { parts.append(b) }
        if settings.showModel, let m = exif.model {
            // 机型已带品牌前缀就不重复品牌
            if let b = exif.brand, settings.showBrand,
               m.lowercased().hasPrefix(b.lowercased()) {
                parts = [m]
            } else {
                parts.append(m)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private var paramLine: String? {
        var parts: [String] = []
        if settings.showFocal, let v = exif.focal { parts.append(v) }
        if settings.showAperture, let v = exif.aperture { parts.append(v) }
        if settings.showShutter, let v = exif.shutter { parts.append(v) }
        if settings.showISO, let v = exif.iso { parts.append(v) }
        if settings.showLens, let v = exif.lens { parts.append(v) }
        if settings.showDate, let v = exif.date { parts.append(v) }
        if settings.showSize, let v = exif.size { parts.append(v) }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    var body: some View {
        let hasParams = brandLine != nil || paramLine != nil
        let sidePad = 28 * sf
        let topPad = 36 * sf
        let bottomArea: CGFloat = hasParams ? 86 * sf : 36 * sf
        let availW = max(size.width - sidePad * 2, 10)
        let availH = max(size.height - topPad - bottomArea, 10)
        let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
        let photoW = min(availW, availH * aspect)
        let photoH = photoW / max(aspect, 0.01)

        ZStack {
            // 底层：同一张照片扩大铺满 + 模糊层。放大溢出，模糊后边缘不露白。
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size.width + settings.blur * sf * 4,
                       height: size.height + settings.blur * sf * 4)
                .blur(radius: settings.blur * sf)
                .clipped()
            // 底部压暗一点，参数白字才看得清（参考图底部也是渐暗的）
            LinearGradient(colors: [.clear, .black.opacity(0.28)],
                           startPoint: .center, endPoint: .bottom)

            VStack(spacing: 0) {
                Spacer(minLength: topPad)
                // 照片本体：完整显示不裁切，圆角 + 四周阴影
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: photoW, height: photoH)
                    .clipShape(RoundedRectangle(cornerRadius: settings.cornerRadius * sf))
                    .shadow(color: .black.opacity(settings.shadowOpacity),
                            radius: settings.shadowRadius * sf,
                            x: 0, y: settings.shadowRadius * sf * 0.35)
                if hasParams {
                    VStack(spacing: 3 * sf) {
                        if let brand = brandLine {
                            Text(brand)
                                .font(.system(size: 17 * sf, weight: .bold))
                        }
                        if let params = paramLine {
                            Text(params)
                                .font(.system(size: 13 * sf, weight: .medium))
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.35), radius: 4 * sf, x: 0, y: 1 * sf)
                    .padding(.top, 18 * sf)
                    .padding(.horizontal, sidePad)
                }
                Spacer(minLength: 20 * sf)
            }
            .frame(width: size.width, height: size.height)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    /// 导出画布：横图宽 2000，竖图宽 1600，高度按本体比例 + 边距 + 参数区推导。
    static func exportSize(image: UIImage, exif: PhotoEXIF, settings: PhotoSettings) -> CGSize {
        let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
        let width: CGFloat = aspect >= 1 ? 2000 : 1600
        let sf = width / 390
        let hasParams = (settings.showBrand && exif.brand != nil)
            || (settings.showModel && exif.model != nil)
            || (settings.showFocal && exif.focal != nil)
            || (settings.showAperture && exif.aperture != nil)
            || (settings.showShutter && exif.shutter != nil)
            || (settings.showISO && exif.iso != nil)
            || (settings.showLens && exif.lens != nil)
            || (settings.showDate && exif.date != nil)
            || (settings.showSize && exif.size != nil)
        let photoW = width - 56 * sf
        let photoH = photoW / max(aspect, 0.01)
        let height = 36 * sf + photoH + (hasParams ? 86 * sf : 36 * sf)
        return CGSize(width: width, height: height.rounded())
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
                .frame(width: 40, height: 40)
                .background(Color.black.opacity(0.35), in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 0.5))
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
                      range: 0...0.8, text: "\(Int((item.settings.shadowOpacity * 100).rounded()))%")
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

    // MARK: 导出

    @MainActor
    private func renderExport() -> UIImage? {
        guard let item, let img = store.image(for: item, maxPixel: 2400) else { return nil }
        let canvas = PhotoCompositionView.exportSize(image: img, exif: item.exif, settings: item.settings)
        let view = PhotoCompositionView(image: img, exif: item.exif,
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
            guard let img = renderExport() else {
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
                    PHAssetCreationRequest.creationRequestForAsset(from: img)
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
