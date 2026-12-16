import SwiftUI
import PhotosUI
import Photos
import AVFoundation
import CoreImage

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
    @State private var dragStartIndex: Int? = nil   // 滑动多选起点
    @State private var dragSelecting = true         // 这次滑动是选中还是取消

    private var gridHeight: CGFloat {
        let width = UIScreen.main.bounds.width
        let cell = (width - 40 - 20) / 3
        let rows = ceil(Double(store.items.count) / 3)
        return CGFloat(rows) * cell + CGFloat(max(rows - 1, 0)) * 10 + 24
    }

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
                    GeometryReader { geo in
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(store.items) { item in
                                thumbnail(item)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 24)
                        .coordinateSpace(name: "photoGrid")
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 12,
                                        coordinateSpace: .named("photoGrid"))
                                .onChanged { value in
                                    guard selecting else { return }
                                    // 横向滑动才连选，纵向留给滚动
                                    if dragStartIndex == nil,
                                       abs(value.translation.width)
                                           < abs(value.translation.height) {
                                        return
                                    }
                                    let cell = (geo.size.width - 40 - 20) / 3
                                    let col = Int((value.location.x - 20) / (cell + 10))
                                    let row = Int(value.location.y / (cell + 10))
                                    guard col >= 0, col < 3, row >= 0 else { return }
                                    let index = row * 3 + col
                                    guard index < store.items.count else { return }
                                    if dragStartIndex == nil {
                                        dragStartIndex = index
                                        dragSelecting = !checkedIDs.contains(
                                            store.items[index].id)
                                    }
                                    let lo = min(dragStartIndex!, index)
                                    let hi = max(dragStartIndex!, index)
                                    for i in lo...hi {
                                        if dragSelecting {
                                            checkedIDs.insert(store.items[i].id)
                                        } else {
                                            checkedIDs.remove(store.items[i].id)
                                        }
                                    }
                                }
                                .onEnded { _ in dragStartIndex = nil }
                        )
                    }
                    .frame(height: gridHeight)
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
                    // 先按实况图拿（静态图+配对视频一起，不用相册权限），不是实况再拿静态图
                    var data: Data? = nil
                    var videoData: Data? = nil
                    if let live = try? await picked.loadTransferable(type: PHLivePhoto.self) {
                        let resources = PHAssetResource.assetResources(for: live)
                        if let photo = resources.first(where: { $0.type == .photo }) {
                            data = await Self.resourceData(photo)
                        }
                        if let video = resources.first(where: { $0.type == .pairedVideo }) {
                            videoData = await Self.resourceData(video)
                        }
                    }
                    if data == nil {
                        data = try? await picked.loadTransferable(type: Data.self)
                        videoData = await Self.livePhotoVideoData(for: picked)
                    }
                    if let data {
                        let added = await MainActor.run {
                            store.add(data: data, videoData: videoData)
                        }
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
                    openPicker()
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
                openPicker()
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

    private func openPicker() {
        showPicker = true
    }

    private static func resourceData(_ resource: PHAssetResource) async -> Data? {
        await withCheckedContinuation { continuation in
            var data = Data()
            PHAssetResourceManager.default().requestData(
                for: resource, options: nil,
                dataReceivedHandler: { data.append($0) },
                completionHandler: { error in
                    continuation.resume(returning: error == nil && !data.isEmpty ? data : nil)
                })
        }
    }

    /// 实况图：取配对视频数据，不是实况或没权限返回 nil
    private static func livePhotoVideoData(for picked: PhotosPickerItem) async -> Data? {
        guard let identifier = picked.itemIdentifier else { return nil }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil)
        guard let asset = assets.firstObject,
              asset.mediaSubtypes.contains(.photoLive) else { return nil }
        let resources = PHAssetResource.assetResources(for: asset)
        guard let video = resources.first(where: { $0.type == .pairedVideo }) else { return nil }
        return await withCheckedContinuation { continuation in
            var data = Data()
            PHAssetResourceManager.default().requestData(
                for: video, options: nil,
                dataReceivedHandler: { data.append($0) },
                completionHandler: { error in
                    continuation.resume(returning: error == nil ? data : nil)
                })
        }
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
                    PhotoThumbnailImage(store: store, item: item)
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
                .overlay(alignment: .topLeading) {
                    if item.videoFileName != nil {
                        Text("实况")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.45), in: Capsule())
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

/// 缩略图异步解码：先占位，解好再填，避免启动/滚动时主线程卡住白屏
private struct PhotoThumbnailImage: View {
    let store: PhotoStore
    let item: PhotoItem
    @State private var image: UIImage? = nil

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.secondary.opacity(0.2)
                    .overlay(Image(systemName: "photo").foregroundColor(.secondary))
            }
        }
        .task(id: item.id) {
            if let hit = store.cachedImage(for: item, maxPixel: 600) {
                image = hit
                return
            }
            let decoded = await Task.detached(priority: .userInitiated) {
                store.image(for: item, maxPixel: 600)
            }.value
            image = decoded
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
    var liveURL: URL? = nil
    var onLiveFinish: (() -> Void)? = nil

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

    /// 第二行片段：其他参数一组统一字号，自定义参数也归这一组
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
            entries.append(("custom-\(custom.id.uuidString)", custom.text, settings.paramFontSize))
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
            if i > 0 {
                var space = AttributedString("  ")
                space.font = .system(size: CGFloat(seg.fontSize) * sf, weight: .medium)
                result += space
            }
            var part = AttributedString(seg.text)
            part.font = .system(size: CGFloat(seg.fontSize) * sf, weight: .medium)
            result += part
        }
        return result
    }

    private var hasParams: Bool { filledFormat() != nil || brandLine != nil || !paramSegments.isEmpty }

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
        (settings.backgroundMode == 1 && settings.backgroundStyle == 1) ? .black : .white
    }

    /// 不使用底层时参数只能在图内：下方→图内下，上方→图内上
    private var effectivePosition: Int {
        guard settings.backgroundMode == 2 else { return settings.paramPosition }
        return (settings.paramPosition == 1 || settings.paramPosition == 3) ? 3 : 2
    }

    /// 自定义格式填数据：{品牌} {机型} {焦距} {光圈} {快门} {ISO} {镜头} {时间} {尺寸} {自定义}
    private func filledFormat() -> [String]? {
        guard settings.useCustomFormat else { return nil }
        let format = [settings.customFormatLine1, settings.customFormatLine2]
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !format.isEmpty else { return nil }
        let customText = settings.customParams.filter { $0.show && !$0.text.isEmpty }
            .map(\.text).joined(separator: " ")
        let values: [(String, String)] = [
            ("{品牌}", exif.brand ?? ""), ("{brand}", exif.brand ?? ""),
            ("{机型}", exif.model ?? ""), ("{model}", exif.model ?? ""),
            ("{焦距}", exif.focal ?? ""), ("{focal}", exif.focal ?? ""),
            ("{光圈}", exif.aperture ?? ""), ("{aperture}", exif.aperture ?? ""),
            ("{快门}", exif.shutter ?? ""), ("{shutter}", exif.shutter ?? ""),
            ("{ISO}", exif.iso ?? ""), ("{iso}", exif.iso ?? ""),
            ("{镜头}", exif.lens ?? ""), ("{lens}", exif.lens ?? ""),
            ("{时间}", exif.date ?? ""), ("{date}", exif.date ?? ""),
            ("{尺寸}", exif.size ?? ""), ("{size}", exif.size ?? ""),
            ("{自定义}", customText), ("{custom}", customText)
        ]
        var filled = format
        for (key, value) in values {
            filled = filled.replacingOccurrences(of: key, with: value)
        }
        let lines = filled.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.split(separator: " ").joined(separator: " ") }
            .filter { !$0.isEmpty }
        return lines.isEmpty ? nil : lines
    }

    @ViewBuilder
    private func paramsView() -> some View {
        // 两行间距收紧，整块在空隙里居中（由外层 frame 居中）
        VStack(alignment: alignment, spacing: 0) {
            if let lines = filledFormat() {
                Text(lines[0])
                    .font(.system(size: CGFloat(settings.brandFontSize) * sf, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.2)
                if lines.count > 1 {
                    Text(lines.dropFirst().joined(separator: " "))
                        .font(.system(size: CGFloat(settings.paramFontSize) * sf, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.2)
                }
            } else {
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
        }
        .foregroundColor(paramTextColor)
        .shadow(color: .black.opacity(settings.backgroundMode == 1 ? 0 : 0.35),
                radius: 4 * sf, x: 0, y: 1 * sf)
    }

    var body: some View {
        let sidePad = settings.backgroundMode == 2 ? 0 : Self.sidePad * sf
        let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
        // 上下空隙 = 左右边距按比例折算，画布和本体同比例
        let verticalTotal = settings.backgroundMode == 2 ? 0 : 64 * sf / max(aspect, 0.01)
        let topArea: CGFloat = effectivePosition == 1 ? verticalTotal * 0.72
            : effectivePosition >= 2 ? verticalTotal / 2 : verticalTotal * 0.28
        let bottomArea: CGFloat = verticalTotal - topArea
        let availW = max(size.width - sidePad * 2, 10)
        let availH = max(size.height - topArea - bottomArea, 10)
        let photoW = min(availW, availH * aspect)
        let photoH = photoW / max(aspect, 0.01)
        let photoCenterY = topArea + availH / 2

        ZStack {
            if settings.backgroundMode == 0 {
                // 底层：按本体比例放大盖住画布，中心对齐本体中心
                let bgW = max(size.width, size.height * aspect)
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
            } else if settings.backgroundMode == 1 {
                switch settings.backgroundStyle {
                case 1: Color.white
                case 2: Color.gray
                default: Color.black
                }
            }

            if let liveURL {
                let bgW = max(size.width, size.height * aspect)
                let bgH = bgW / max(aspect, 0.01)
                LiveLayersView(
                    url: liveURL,
                    bgRect: settings.backgroundMode == 0
                        ? CGRect(x: (size.width - bgW) / 2, y: photoCenterY - bgH / 2,
                                 width: bgW, height: bgH)
                        : .zero,
                    mainRect: CGRect(x: (size.width - photoW) / 2, y: photoCenterY - photoH / 2,
                                     width: photoW, height: photoH),
                    cornerRadius: settings.backgroundMode == 2 ? 0 : settings.cornerRadius * sf,
                    blurRadius: settings.blur * sf,
                    shadowRadius: settings.shadowRadius * sf,
                    shadowOpacity: settings.backgroundMode == 2 ? 0 : settings.shadowOpacity,
                    onFinish: { onLiveFinish?() })
                    .frame(width: size.width, height: size.height)
            }

            VStack(spacing: 0) {
                if hasParams && effectivePosition == 1 {
                    paramsView()
                        .frame(maxWidth: .infinity, alignment: frameAlignment)
                        .padding(.horizontal, sidePad)
                        .frame(height: topArea)
                } else {
                    Spacer(minLength: topArea)
                }

                ZStack(alignment: effectivePosition == 3 ? .top : .bottom) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: photoW, height: photoH)
                        .opacity(liveURL == nil ? 1 : 0)
                        .clipShape(RoundedRectangle(cornerRadius: settings.backgroundMode == 2 ? 0 : settings.cornerRadius * sf))
                        .shadow(color: .black.opacity(settings.backgroundMode == 2 ? 0 : settings.shadowOpacity),
                                radius: settings.shadowRadius * sf,
                                x: 0, y: settings.shadowRadius * sf * 0.35)
                    if hasParams && effectivePosition >= 2 {
                        paramsView()
                            .padding(.horizontal, 16 * sf)
                            .padding(.vertical, 14 * sf)
                            .frame(width: photoW, alignment: frameAlignment)
                    }
                }
                .frame(height: availH)

                if hasParams && effectivePosition == 0 {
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

    /// 只含参数文字的透明图，合成实况视频时盖在每一帧上
    @MainActor
    func paramsOverlayImage() -> UIImage? {
        let sidePad = settings.backgroundMode == 2 ? 0 : Self.sidePad * sf
        let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
        let verticalTotal = settings.backgroundMode == 2 ? 0 : 64 * sf / max(aspect, 0.01)
        let topArea: CGFloat = effectivePosition == 1 ? verticalTotal * 0.72
            : effectivePosition >= 2 ? verticalTotal / 2 : verticalTotal * 0.28
        let bottomArea: CGFloat = verticalTotal - topArea
        let availW = max(size.width - sidePad * 2, 10)
        let availH = max(size.height - topArea - bottomArea, 10)
        let photoW = min(availW, availH * aspect)
        let overlay = ZStack {
            Color.clear
            VStack(spacing: 0) {
                if hasParams && effectivePosition == 1 {
                    paramsView()
                        .frame(maxWidth: .infinity, alignment: frameAlignment)
                        .padding(.horizontal, sidePad)
                        .frame(height: topArea)
                } else {
                    Spacer(minLength: topArea)
                }
                ZStack(alignment: effectivePosition == 3 ? .top : .bottom) {
                    Color.clear.frame(width: photoW, height: availH)
                    if hasParams && effectivePosition >= 2 {
                        paramsView()
                            .padding(.horizontal, 16 * sf)
                            .padding(.vertical, 14 * sf)
                            .frame(width: photoW, alignment: frameAlignment)
                    }
                }
                .frame(height: availH)
                if hasParams && effectivePosition == 0 {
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
        let renderer = ImageRenderer(content: overlay)
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(size)
        return renderer.uiImage
    }

    /// 导出画布：本体按原图像素宽（画质不降低），画布与本体同比例。
    static func exportSize(image: UIImage, exif: PhotoEXIF, settings: PhotoSettings) -> CGSize {
        let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
        let pixelW = image.size.width * image.scale
        // 本体宽 = 画布宽 - 64sf，sf = 画布宽/390
        let width = settings.backgroundMode == 2
            ? pixelW : pixelW / (1 - 64.0 / 390.0)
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
    @Environment(\.colorScheme) private var colorScheme

    @State private var showControls = true
    @State private var toast: String? = nil
    @State private var shareURL: URL? = nil
    @State private var showDeleteConfirm = false
    @State private var working = false
    @State private var expandedSection: String? = "style"
    @State private var showSavePreset = false
    @State private var presetName = ""
    @State private var exportFileSize: String? = nil
    @FocusState private var formatField: Int?
    @State private var showAddCustom = false
    @State private var playingLive = false
    @State private var liveInfo: String? = nil
    @State private var customText = ""

    private var item: PhotoItem? {
        store.items.first { $0.id == itemID }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 背景跟随深色/浅色模式
                (colorScheme == .dark ? Color.black : Color(white: 0.96))
                    .ignoresSafeArea()
                VStack(spacing: 10) {
                    topBar
                    if let item, let img = store.image(for: item, maxPixel: 2400) {
                        // 整个合成图按本体照片的比例做成一个小画框居中，
                        // 不再铺满全屏，底部调节面板不会盖住照片和参数
                        let canvas = PhotoCompositionView.exportSize(image: img, exif: item.exif,
                                                                     settings: item.settings)
                        let aspect = canvas.width / max(canvas.height, 1)
                        let availW = geo.size.width - 32
                        let availH = geo.size.height - 86 - (showControls ? 420 : 24)
                        let cardW = min(availW, max(availH, 120) * aspect)
                        let cardH = cardW / aspect
                        Spacer(minLength: 0)
                        PhotoCompositionView(image: img, exif: item.exif,
                                             settings: item.settings,
                                             size: CGSize(width: cardW, height: cardH),
                                             liveURL: playingLive ? store.videoURL(for: item) : nil,
                                             onLiveFinish: { playingLive = false })
                            .overlay(alignment: .bottomLeading) {
                                if item.videoFileName != nil {
                                    VStack(alignment: .leading, spacing: 4) {
                                    Button {
                                        playingLive.toggle()
                                        if playingLive, let url = store.videoURL(for: item) {
                                            Task {
                                                let asset = AVURLAsset(url: url)
                                                if let track = try? await asset.loadTracks(withMediaType: .video).first,
                                                   let natural = try? await track.load(.naturalSize),
                                                   let transform = try? await track.load(.preferredTransform) {
                                                    let size = natural.applying(transform)
                                                    let photo = store.fullImage(for: item)?.size ?? .zero
                                                    await MainActor.run {
                                                        liveInfo = "视频 \(Int(abs(size.width)))×\(Int(abs(size.height))) 照片 \(Int(photo.width))×\(Int(photo.height))"
                                                    }
                                                }
                                            }
                                        }
                                    } label: {
                                        Label(playingLive ? "停止" : "实况",
                                              systemImage: playingLive ? "stop.circle.fill" : "play.circle.fill")
                                            .font(.footnote.weight(.semibold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(Color.black.opacity(0.5), in: Capsule())
                                    }
                                    .buttonStyle(.pressSpring)
                                    .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                                        Task {
                                            var text = "牛马日记实况诊断\n"
                                            if let url = store.videoURL(for: item) {
                                                let asset = AVURLAsset(url: url)
                                                if let track = try? await asset.loadTracks(withMediaType: .video).first,
                                                   let natural = try? await track.load(.naturalSize),
                                                   let transform = try? await track.load(.preferredTransform) {
                                                    let size = natural.applying(transform)
                                                    text += "视频尺寸 \(Int(abs(size.width)))×\(Int(abs(size.height))) 比例 \(String(format: "%.3f", abs(size.width / size.height)))\n"
                                                    text += "视频原始 \(Int(natural.width))×\(Int(natural.height)) transform \(transform)\n"
                                                }
                                            }
                                            if let img = store.fullImage(for: item) {
                                                text += "照片尺寸 \(Int(img.size.width * img.scale))×\(Int(img.size.height * img.scale)) 比例 \(String(format: "%.3f", img.size.width / img.size.height))\n"
                                            }
                                            text += "画布 \(Int(cardW))×\(Int(cardH)) 模糊 \(Int(item.settings.blur)) 背景模式 \(item.settings.backgroundMode)\n"
                                            await MainActor.run {
                                                UIPasteboard.general.string = text
                                                showToast("诊断已复制，粘贴发我")
                                            }
                                        }
                                    })
                                    if playingLive, let info = liveInfo {
                                        Text(info)
                                            .font(.caption2)
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color.black.opacity(0.5), in: Capsule())
                                    }
                                    }
                                    .padding(10)
                                }
                            }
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
                            .foregroundColor(.primary)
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
                .foregroundColor((colorScheme == .dark ? Color.white : Color.black)
                    .opacity(dimmed ? 0.55 : 1))
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.08),
                        radius: 3, x: 0, y: 1)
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
                    segmentedRow("背景", options: ["底层图片", "纯色", "不使用"],
                                 selection: intBinding(item, \.backgroundMode))
                    if item.settings.backgroundMode == 1 {
                        segmentedRow("底色", options: ["黑", "白", "灰"],
                                     selection: intBinding(item, \.backgroundStyle))
                    }
                    if item.settings.backgroundMode == 2 {
                        Text("画布就是本体图片大小，参数只能显示在图内")
                            .font(.caption)
                            .foregroundColor(.secondary)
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
                    // 自定义格式：直接两行，按格式填数据，留空用上面的开关默认显示
                    HStack {
                        Text("自定义格式")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                        if !item.settings.customFormatLine1.isEmpty
                            || !item.settings.customFormatLine2.isEmpty {
                            Button("清空") {
                                store.updateSettings(id: item.id) {
                                    $0.customFormatLine1 = ""
                                    $0.customFormatLine2 = ""
                                }
                            }
                            .font(.footnote.weight(.semibold))
                            .buttonStyle(.pressSpring)
                        }
                    }
                    .padding(.top, 6)
                    Toggle(isOn: Binding(
                        get: { store.items.first { $0.id == item.id }?.settings.useCustomFormat ?? false },
                        set: { newValue in
                            store.updateSettings(id: item.id) { $0.useCustomFormat = newValue }
                        }
                    )) {
                        Text("使用自定义格式")
                            .font(.subheadline)
                    }
                    .frame(height: 36)
                    formatRow(item, title: "第一行", keyPath: \.customFormatLine1,
                              placeholder: "{品牌} {机型}", field: 1)
                    formatRow(item, title: "第二行", keyPath: \.customFormatLine2,
                              placeholder: "{焦距} {光圈} {快门} {ISO}", field: 2)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(["{品牌}", "{机型}", "{焦距}", "{光圈}", "{快门}",
                                     "{ISO}", "{镜头}", "{时间}", "{尺寸}"], id: \.self) { token in
                                Button(token) { insertFormatToken(item, token) }
                                    .font(.footnote.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.primary.opacity(0.08), in: Capsule())
                                    .buttonStyle(.pressSpring)
                            }
                        }
                    }
                    Text("开关关了就按上面自动识别的参数显示；开了才用自定义格式。点占位符插入到正在编辑的那一行。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                categorySection("font", "字号", icon: "textformat.size") {
                    sliderRow("品牌机型", value: doubleBinding(item, \.brandFontSize),
                              range: 4...40, text: "\(Int(item.settings.brandFontSize.rounded()))")
                    sliderRow("其他参数", value: doubleBinding(item, \.paramFontSize),
                              range: 4...40, text: "\(Int(item.settings.paramFontSize.rounded()))")
                }

                categorySection("position", "参数位置", icon: "arrow.up.and.down.and.arrow.left.and.right") {
                    segmentedRow("位置", options: ["下方", "上方", "图内下", "图内上"],
                                 selection: intBinding(item, \.paramPosition),
                                 disabled: item.settings.backgroundMode == 2 ? [0, 1] : [])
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
                    ForEach(Array(exportQualityOptions(item).enumerated()), id: \.offset) { idx, option in
                        HStack(spacing: 10) {
                            Button {
                                store.updateSettings(id: item.id) { $0.exportQuality = idx }
                                exportFileSize = nil
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: item.settings.exportQuality == idx
                                          ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(item.settings.exportQuality == idx ? .blue : .secondary)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(option.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(.primary)
                                        Text(option.detail)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Text(option.dimensions)
                                        .font(.footnote.monospacedDigit())
                                        .foregroundColor(.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.pressSpring)
                            Button("导出") { saveToAlbum(quality: idx) }
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                                .background(Color.blue.opacity(0.85), in: Capsule())
                                .buttonStyle(.pressSpring)
                        }
                        .frame(height: 40)
                    }
                    HStack {
                        Text("当前画质文件大小")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        Spacer()
                        if let exportFileSize {
                            Text(exportFileSize)
                                .font(.footnote.weight(.semibold).monospacedDigit())
                        } else {
                            Button("计算") { computeExportFileSize() }
                                .font(.footnote.weight(.semibold))
                                .buttonStyle(.pressSpring)
                        }
                    }
                    .frame(height: 30)
                }
            }
            .padding(14)
        }
        .frame(maxHeight: 392)
        .scrollDismissesKeyboard(.interactively)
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

    /// 每档画质对应的导出尺寸（按这张照片原图算）
    private func exportQualityOptions(_ item: PhotoItem)
        -> [(name: String, detail: String, dimensions: String)] {
        var pixelW: CGFloat = 4032
        var pixelH: CGFloat = 3024
        if let size = item.exif.size {
            let parts = size.split(separator: "×").compactMap { Double($0) }
            if parts.count == 2 {
                pixelW = CGFloat(parts[0])
                pixelH = CGFloat(parts[1])
            }
        }
        let canvasW = item.settings.backgroundMode == 2
            ? pixelW : pixelW / (1 - 64.0 / 390.0)
        let canvasH = canvasW * pixelH / max(pixelW, 1)
        func dims(_ maxEdge: CGFloat?) -> String {
            var w = canvasW, h = canvasH
            if let maxEdge, max(w, h) > maxEdge {
                let scale = maxEdge / max(w, h)
                w *= scale
                h *= scale
            }
            return "\(Int(w.rounded()))×\(Int(h.rounded()))"
        }
        return [
            ("原画", "PNG，画质不降低，文件最大", dims(nil)),
            ("高", "JPEG 95%，原分辨率", dims(nil)),
            ("中", "JPEG 80%，长边 2560", dims(2560)),
            ("小", "JPEG 70%，长边 1600，适合发消息", dims(1600))
        ]
    }

    private func computeExportFileSize() {
        exportFileSize = "计算中…"
        Task { @MainActor in
            if let exported = renderExportData() {
                let mb = Double(exported.data.count) / 1_048_576
                exportFileSize = mb >= 1
                    ? String(format: "%.1f MB", mb)
                    : "\(max(exported.data.count / 1024, 1)) KB"
            } else {
                exportFileSize = "计算失败"
            }
        }
    }

    private func formatRow(_ item: PhotoItem, title: String,
                           keyPath: WritableKeyPath<PhotoSettings, String>,
                           placeholder: String, field: Int) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.subheadline)
                .frame(width: 48, alignment: .leading)
            TextField(placeholder, text: Binding(
                get: { store.items.first { $0.id == item.id }?.settings[keyPath: keyPath] ?? "" },
                set: { newValue in
                    store.updateSettings(id: item.id) { $0[keyPath: keyPath] = newValue }
                }
            ))
            .font(.subheadline.monospaced())
            .focused($formatField, equals: field)
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func insertFormatToken(_ item: PhotoItem, _ token: String) {
        let keyPath: WritableKeyPath<PhotoSettings, String> =
            formatField == 2 ? \.customFormatLine2 : \.customFormatLine1
        store.updateSettings(id: item.id) { s in
            if !s[keyPath: keyPath].isEmpty && !s[keyPath: keyPath].hasSuffix(" ") {
                s[keyPath: keyPath] += " "
            }
            s[keyPath: keyPath] += token
        }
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
                              selection: Binding<Int>,
                              disabled: Set<Int> = []) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.subheadline)
                .frame(width: 64, alignment: .leading)
            HStack(spacing: 3) {
                ForEach(Array(options.enumerated()), id: \.offset) { idx, name in
                    let isDisabled = disabled.contains(idx)
                    Button(name) { selection.wrappedValue = idx }
                        .font(.footnote.weight(selection.wrappedValue == idx ? .semibold : .regular))
                        .foregroundColor(isDisabled ? .secondary.opacity(0.5)
                                         : selection.wrappedValue == idx ? .white : .primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(selection.wrappedValue == idx && !isDisabled
                                    ? Color.blue.opacity(0.85) : Color.clear,
                                    in: Capsule())
                        .disabled(isDisabled)
                        .buttonStyle(.pressSpring)
                }
            }
            .padding(3)
            .background(Color.primary.opacity(0.08), in: Capsule())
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
    private func renderExportData(quality override: Int? = nil) -> (data: Data, ext: String)? {
        guard let item, var img = renderExport() else { return nil }
        switch override ?? item.settings.exportQuality {
        case 1:
            guard let data = img.jpegData(compressionQuality: 0.95) else { return nil }
            return (data, "jpg")
        case 2, 3:
            let chosen = override ?? item.settings.exportQuality
            let maxEdge: CGFloat = chosen == 2 ? 2560 : 1600
            let quality: CGFloat = chosen == 2 ? 0.8 : 0.7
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

    private func saveToAlbum(quality: Int? = nil) {
        guard !working else { return }
        working = true
        Task { @MainActor in
            defer { working = false }
            guard let exported = renderExportData(quality: quality) else {
                showToast("生成失败")
                return
            }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                showToast("没给相册权限，保存不了")
                return
            }
            do {
                // 实况图：把整张合成图逐帧做成视频（底图模糊层一起动），再和做好的图配对
                if let item, let videoURL = store.videoURL(for: item),
                   let img = store.fullImage(for: item) {
                    showToast("正在生成实况图…", duration: 30)
                    let identifier = UUID().uuidString
                    let canvas = PhotoCompositionView.exportSize(
                        image: img, exif: item.exif, settings: item.settings)
                    let scale = min(1080 / max(canvas.width, 1), 1)
                    var renderSize = CGSize(width: (canvas.width * scale / 2).rounded() * 2,
                                            height: (canvas.height * scale / 2).rounded() * 2)
                    if renderSize.width < 2 { renderSize.width = 2 }
                    if renderSize.height < 2 { renderSize.height = 2 }
                    let overlay = PhotoCompositionView(
                        image: img, exif: item.exif, settings: item.settings,
                        size: renderSize).paramsOverlayImage()
                    let settings = item.settings
                    let renderedURL = await Task.detached(priority: .userInitiated) {
                        await Self.renderLiveCompositionVideo(
                            sourceURL: videoURL, canvasSize: renderSize,
                            imageAspect: img.size.width / max(img.size.height, 1),
                            settings: settings, paramsOverlay: overlay,
                            identifier: identifier)
                    }.value
                    if let renderedURL,
                       let liveData = Self.livePhotoJPEGData(from: exported.data,
                                                             identifier: identifier) {
                        try await PHPhotoLibrary.shared().performChanges {
                            let request = PHAssetCreationRequest.forAsset()
                            request.addResource(with: .photo, data: liveData, options: nil)
                            request.addResource(with: .pairedVideo, fileURL: renderedURL,
                                                options: nil)
                        }
                        showToast("已保存实况图到相册")
                    } else {
                        try await PHPhotoLibrary.shared().performChanges {
                            let request = PHAssetCreationRequest.forAsset()
                            request.addResource(with: .photo, data: exported.data, options: nil)
                        }
                        showToast("实况生成失败，已保存静态图")
                    }
                } else {
                    try await PHPhotoLibrary.shared().performChanges {
                        let request = PHAssetCreationRequest.forAsset()
                        request.addResource(with: .photo, data: exported.data, options: nil)
                    }
                    showToast("已保存到相册")
                }
            } catch {
                showToast("保存失败")
            }
        }
    }

    /// 给做好的图写入和配对视频相同的 asset identifier，系统才认成一张实况图
    private static func livePhotoJPEGData(from data: Data, identifier: String) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) else { return nil }
        _ = type
        var properties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
            as? [String: Any]) ?? [:]
        var makerApple = (properties[kCGImagePropertyMakerAppleDictionary as String]
            as? [String: Any]) ?? [:]
        makerApple["17"] = identifier
        properties[kCGImagePropertyMakerAppleDictionary as String] = makerApple
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImageFromSource(destination, source, 0, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }


    /// 把合成图逐帧渲染成视频：底层模糊视频 + 本体视频 + 参数，存回相册播放时整张一起动
    private static func renderLiveCompositionVideo(
        sourceURL: URL, canvasSize: CGSize, imageAspect: CGFloat,
        settings: PhotoSettings, paramsOverlay: UIImage?,
        identifier: String) async -> URL? {
        let asset = AVURLAsset(url: sourceURL)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
        let transform = (try? await track.load(.preferredTransform)) ?? .identity
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        guard reader.canAdd(output) else { return nil }
        reader.add(output)

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("live-\(UUID().uuidString).mov")
        guard let writer = try? AVAssetWriter(outputURL: outURL, fileType: .mov)
        else { return nil }
        let meta = AVMutableMetadataItem()
        meta.identifier = .quickTimeMetadataContentIdentifier
        meta.value = identifier as NSString
        meta.dataType = kCMMetadataBaseDataType_UTF8 as String
        let stillMeta = AVMutableMetadataItem()
        stillMeta.keySpace = .quickTimeMetadata
        stillMeta.key = "com.apple.quicktime.still-image-time" as NSString
        stillMeta.value = NSNumber(value: -1)
        stillMeta.dataType = kCMMetadataBaseDataType_SInt8 as String
        writer.metadata = [meta, stillMeta]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(canvasSize.width),
            AVVideoHeightKey: Int(canvasSize.height),
            AVVideoCleanApertureKey: [
                AVVideoCleanApertureWidthKey: Int(canvasSize.width),
                AVVideoCleanApertureHeightKey: Int(canvasSize.height),
                AVVideoCleanApertureHorizontalOffsetKey: 0,
                AVVideoCleanApertureVerticalOffsetKey: 0
            ],
            AVVideoPixelAspectRatioKey: [
                AVVideoPixelAspectRatioHorizontalSpacingKey: 1,
                AVVideoPixelAspectRatioVerticalSpacingKey: 1
            ]
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(canvasSize.width),
                kCVPixelBufferHeightKey as String: Int(canvasSize.height)
            ])
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        guard reader.startReading(), writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)

        // 合成几何（和 PhotoCompositionView 同一套公式）
        let sf = canvasSize.width / 390
        let aspect = max(imageAspect, 0.01)
        let sidePad = settings.backgroundMode == 2 ? 0 : 32 * sf
        let verticalTotal = settings.backgroundMode == 2 ? 0 : 64 * sf / aspect
        let position = settings.backgroundMode == 2
            ? ((settings.paramPosition == 1 || settings.paramPosition == 3) ? 3 : 2)
            : settings.paramPosition
        let topArea: CGFloat = position == 1 ? verticalTotal * 0.72
            : position >= 2 ? verticalTotal / 2 : verticalTotal * 0.28
        let availW = max(canvasSize.width - sidePad * 2, 10)
        let availH = max(canvasSize.height - verticalTotal, 10)
        let photoW = min(availW, availH * aspect)
        let photoH = photoW / aspect
        let photoCenterY = topArea + availH / 2
        let photoRect = CGRect(x: (canvasSize.width - photoW) / 2,
                               y: photoCenterY - photoH / 2,
                               width: photoW, height: photoH)
        let bgW = max(canvasSize.width, canvasSize.height * aspect)
        let bgRect = CGRect(x: (canvasSize.width - bgW) / 2,
                            y: photoCenterY - (bgW / aspect) / 2,
                            width: bgW, height: bgW / aspect)
        let ciContext = CIContext(options: [.useSoftwareRenderer: false])
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        var frameCount = 0
        while let sample = output.copyNextSampleBuffer() {
            guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            let time = CMSampleBufferGetPresentationTimeStamp(sample)
            let flipY = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
            let ciTransform = flipY.concatenating(transform).concatenating(flipY)
            var ci = CIImage(cvPixelBuffer: buffer).transformed(by: ciTransform)
            ci = ci.transformed(by: CGAffineTransform(
                translationX: -ci.extent.origin.x, y: -ci.extent.origin.y))
            guard let frameCG = ciContext.createCGImage(ci, from: ci.extent)
            else { continue }
            let frame = UIImage(cgImage: frameCG)
            // 底层模糊帧
            var blurred: UIImage? = nil
            if settings.backgroundMode == 0 {
                let smallScale = 480 / max(ci.extent.width, 1)
                var small = ci.transformed(by: CGAffineTransform(
                    scaleX: smallScale, y: smallScale))
                small = small.clampedToExtent()
                    .applyingGaussianBlur(
                        sigma: max(settings.blur * sf * 0.45 * 480 / max(bgRect.width, 1), 0.1))
                    .cropped(to: CGRect(x: 0, y: 0, width: 480,
                                        height: ci.extent.height * smallScale))
                if let cg = ciContext.createCGImage(small, from: small.extent) {
                    blurred = UIImage(cgImage: cg)
                }
            }
            let composed = UIGraphicsImageRenderer(size: canvasSize, format: format)
                .image { ctx in
                    let cg = ctx.cgContext
                    if settings.backgroundMode == 0, let blurred {
                        let vAspect = frame.size.width / max(frame.size.height, 1)
                        let bH = bgRect.width / max(vAspect, 0.01)
                        blurred.draw(in: CGRect(x: bgRect.minX,
                                                y: bgRect.midY - bH / 2,
                                                width: bgRect.width, height: bH))
                        // 四周压暗 + 底部渐暗，和静态层一致
                        let colors = [UIColor.clear.cgColor,
                                      UIColor.black.withAlphaComponent(0.30).cgColor]
                        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                                 colors: colors as CFArray,
                                                 locations: [0.35, 0.85]) {
                            cg.drawRadialGradient(
                                grad,
                                startCenter: CGPoint(x: canvasSize.width / 2,
                                                     y: canvasSize.height / 2),
                                startRadius: canvasSize.width * 0.35,
                                endCenter: CGPoint(x: canvasSize.width / 2,
                                                   y: canvasSize.height / 2),
                                endRadius: canvasSize.width * 0.85, options: [])
                        }
                        let linColors = [UIColor.clear.cgColor,
                                         UIColor.black.withAlphaComponent(0.28).cgColor]
                        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                                 colors: linColors as CFArray,
                                                 locations: [0.5, 1.0]) {
                            cg.drawLinearGradient(
                                grad,
                                start: CGPoint(x: 0, y: canvasSize.height / 2),
                                end: CGPoint(x: 0, y: canvasSize.height), options: [])
                        }
                    } else if settings.backgroundMode == 1 {
                        let color: UIColor = settings.backgroundStyle == 1 ? .white
                            : settings.backgroundStyle == 2 ? .gray : .black
                        color.setFill()
                        cg.fill(CGRect(origin: .zero, size: canvasSize))
                    }
                    // 本体（圆角 + 阴影）
                    cg.saveGState()
                    if settings.backgroundMode != 2 {
                        cg.setShadow(offset: CGSize(
                            width: 0, height: settings.shadowRadius * sf * 0.35),
                            blur: settings.shadowRadius * sf,
                            color: UIColor.black.withAlphaComponent(
                                settings.shadowOpacity).cgColor)
                    }
                    let corner = settings.backgroundMode == 2
                        ? 0 : settings.cornerRadius * sf
                    let path = UIBezierPath(roundedRect: photoRect, cornerRadius: corner)
                    cg.addPath(path.cgPath)
                    cg.clip()
                    let vAspect = frame.size.width / max(frame.size.height, 1)
                    let fH = photoRect.width / max(vAspect, 0.01)
                    frame.draw(in: CGRect(x: photoRect.minX,
                                          y: photoRect.midY - fH / 2,
                                          width: photoRect.width, height: fH))
                    cg.restoreGState()
                    paramsOverlay?.draw(in: CGRect(origin: .zero, size: canvasSize))
                }
            guard let cgImage = composed.cgImage,
                  let pool = adaptor.pixelBufferPool else { continue }
            var pixelBuffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer)
            guard let pixelBuffer else { continue }
            CVPixelBufferLockBaseAddress(pixelBuffer, [])
            if let base = CVPixelBufferGetBaseAddress(pixelBuffer),
               let context = CGContext(
                   data: base, width: Int(canvasSize.width),
                   height: Int(canvasSize.height), bitsPerComponent: 8,
                   bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                   space: CGColorSpaceCreateDeviceRGB(),
                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                       | CGBitmapInfo.byteOrder32Little.rawValue) {
                context.draw(cgImage, in: CGRect(origin: .zero, size: canvasSize))
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
            while !input.isReadyForMoreMediaData {
                try? await Task.sleep(nanoseconds: 5_000_000)
            }
            adaptor.append(pixelBuffer, withPresentationTime: time)
            frameCount += 1
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed, frameCount > 0 else { return nil }
        return outURL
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

    private func showToast(_ text: String, duration: Double = 1.8) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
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


/// 实况图配对视频播放：播完自动停，点一下也能停
/// 实况播放：本体视频 + 底层逐帧模糊的同一视频，同步动；首帧准备好才淡入（不黑屏）
private struct LiveLayersView: UIViewRepresentable {
    let url: URL
    let bgRect: CGRect
    let mainRect: CGRect
    let cornerRadius: CGFloat
    let blurRadius: CGFloat
    let shadowRadius: CGFloat
    let shadowOpacity: CGFloat
    var onFinish: () -> Void

    final class LiveUIView: UIView {
        let bgImageView = UIImageView()
        let darkLayer = CAGradientLayer()
        let radialLayer = CAGradientLayer()
        let mainContainer = UIView()
        let mainLayer = AVPlayerLayer()
        var videoAspect: CGFloat = 0.75
        var bgRect: CGRect = .zero
        var mainRect: CGRect = .zero
        var cornerRadius: CGFloat = 0
        var blurRadius: CGFloat = 28
        var shadowRadius: CGFloat = 24
        var shadowOpacity: CGFloat = 0.45
        let shadowView = UIView()
        var videoOutput: AVPlayerItemVideoOutput?
        var videoTransform: CGAffineTransform = .identity
        var displayLink: CADisplayLink?
        private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

        override init(frame: CGRect) {
            super.init(frame: frame)
            bgImageView.contentMode = .scaleAspectFill
            bgImageView.clipsToBounds = true
            darkLayer.colors = [UIColor.clear.cgColor,
                                UIColor.black.withAlphaComponent(0.28).cgColor]
            darkLayer.locations = [0.5, 1.0]
            radialLayer.type = .radial
            radialLayer.colors = [UIColor.clear.cgColor,
                                  UIColor.black.withAlphaComponent(0.30).cgColor]
            radialLayer.locations = [0.35, 0.85]
            radialLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
            radialLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
            mainLayer.videoGravity = .resizeAspectFill
            shadowView.backgroundColor = .clear
            mainContainer.clipsToBounds = true
            mainContainer.layer.addSublayer(mainLayer)
            addSubview(bgImageView)
            layer.addSublayer(radialLayer)
            layer.addSublayer(darkLayer)
            addSubview(mainContainer)
            insertSubview(shadowView, belowSubview: mainContainer)
            alpha = 0
        }
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // 视频比例和照片不同：按宽度对齐，上下多出的裁掉，和静态图同 framing
            let bgH = bgRect.width / max(videoAspect, 0.01)
            bgImageView.frame = CGRect(x: bgRect.minX,
                                       y: bgRect.midY - bgH / 2,
                                       width: bgRect.width, height: bgH)
            radialLayer.frame = bounds
            darkLayer.frame = bounds
            mainContainer.frame = mainRect
            mainContainer.layer.cornerRadius = cornerRadius
            shadowView.frame = mainRect
            shadowView.layer.cornerRadius = cornerRadius
            shadowView.layer.shadowColor = UIColor.black.cgColor
            shadowView.layer.shadowOpacity = Float(shadowOpacity)
            shadowView.layer.shadowRadius = shadowRadius
            shadowView.layer.shadowOffset = CGSize(width: 0, height: shadowRadius * 0.35)
            shadowView.layer.shadowPath = UIBezierPath(
                roundedRect: CGRect(origin: .zero, size: mainRect.size),
                cornerRadius: cornerRadius).cgPath
            shadowView.isHidden = shadowOpacity <= 0
            // 阴影只画在本体外圈，底层内圈不留阴影
            let maskPath = UIBezierPath(rect: CGRect(
                x: -mainRect.minX, y: -mainRect.minY,
                width: bounds.width, height: bounds.height))
            maskPath.append(UIBezierPath(
                roundedRect: CGRect(origin: .zero, size: mainRect.size),
                cornerRadius: cornerRadius))
            let maskLayer = CAShapeLayer()
            maskLayer.path = maskPath.cgPath
            maskLayer.fillRule = .evenOdd
            maskLayer.frame = CGRect(origin: .zero, size: bounds.size)
            shadowView.layer.mask = maskLayer
            let mainH = mainRect.width / max(videoAspect, 0.01)
            mainLayer.frame = CGRect(x: 0, y: (mainRect.height - mainH) / 2,
                                     width: mainRect.width, height: mainH)
            CATransaction.commit()
            bgImageView.isHidden = bgRect == .zero
            radialLayer.isHidden = bgRect == .zero
            darkLayer.isHidden = bgRect == .zero
        }

        func startBlurFrames(player: AVPlayer) {
            guard bgRect != .zero, let item = player.currentItem else { return }
            let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ])
            item.add(output)
            videoOutput = output
            if let track = item.asset.tracks(withMediaType: .video).first {
                videoTransform = track.preferredTransform
            }
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.preferredFramesPerSecond = 24
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        func stopBlurFrames() {
            displayLink?.invalidate()
            displayLink = nil
        }

        @objc private func tick() {
            guard let output = videoOutput else { return }
            let time = output.itemTime(forHostTime: CACurrentMediaTime())
            guard output.hasNewPixelBuffer(forItemTime: time),
                  let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
            else { return }
            let flipY = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
            let ciTransform = flipY.concatenating(videoTransform).concatenating(flipY)
            var image = CIImage(cvPixelBuffer: buffer).transformed(by: ciTransform)
            if image.extent.height > 0 {
                let a = image.extent.width / image.extent.height
                if abs(a - videoAspect) > 0.01 {
                    videoAspect = a
                    setNeedsLayout()
                }
            }
            image = image.transformed(by: CGAffineTransform(
                translationX: -image.extent.origin.x, y: -image.extent.origin.y))
            // 缩到 480 宽再按静态层同样的半径模糊，尽量和静态模糊层一个样
            let scale = 480 / max(image.extent.width, 1)
            image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            image = image.clampedToExtent()
                .applyingGaussianBlur(sigma: max(blurRadius * 0.45 * 480 / max(bgRect.width, 1), 0.1))
                .cropped(to: CGRect(x: 0, y: 0, width: 480,
                                    height: image.extent.height))
            if let cg = ciContext.createCGImage(image, from: image.extent) {
                bgImageView.image = UIImage(cgImage: cg)
            }
        }
    }

    func makeUIView(context: Context) -> LiveUIView {
        let view = LiveUIView()
        view.bgRect = bgRect
        view.mainRect = mainRect
        view.cornerRadius = cornerRadius
        view.blurRadius = blurRadius
        view.shadowRadius = shadowRadius
        view.shadowOpacity = shadowOpacity
        let asset = AVURLAsset(url: url)
        Task { [weak view] in
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let natural = try? await track.load(.naturalSize),
                  let transform = try? await track.load(.preferredTransform)
            else { return }
            let size = natural.applying(transform)
            guard size.width != 0, size.height != 0 else { return }
            await MainActor.run {
                view?.videoAspect = abs(size.width) / abs(size.height)
                view?.setNeedsLayout()
            }
        }
        let player = AVPlayer(url: url)
        view.mainLayer.player = player
        context.coordinator.player = player
        context.coordinator.onFinish = onFinish
        NotificationCenter.default.addObserver(
            context.coordinator, selector: #selector(Coordinator.didFinish),
            name: .AVPlayerItemDidPlayToEndTime, object: player.currentItem)
        context.coordinator.observation = view.mainLayer.observe(\.isReadyForDisplay) { [weak view] layer, _ in
            if layer.isReadyForDisplay {
                DispatchQueue.main.async {
                    UIView.animate(withDuration: 0.18) { view?.alpha = 1 }
                }
            }
        }
        view.startBlurFrames(player: player)
        player.play()
        return view
    }

    func updateUIView(_ uiView: LiveUIView, context: Context) {
        uiView.bgRect = bgRect
        uiView.mainRect = mainRect
        uiView.cornerRadius = cornerRadius
        uiView.blurRadius = blurRadius
        uiView.setNeedsLayout()
    }

    static func dismantleUIView(_ uiView: LiveUIView, coordinator: Coordinator) {
        uiView.stopBlurFrames()
        coordinator.player?.pause()
        coordinator.observation?.invalidate()
        NotificationCenter.default.removeObserver(coordinator)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject {
        var player: AVPlayer?
        var observation: NSKeyValueObservation?
        var onFinish: (() -> Void)?
        @objc func didFinish() {
            DispatchQueue.main.async { self.onFinish?() }
        }
    }
}
