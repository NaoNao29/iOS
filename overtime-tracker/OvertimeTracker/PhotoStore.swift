import Foundation
import UIKit
import ImageIO

// MARK: - 照片页数据
//
// 原图原始数据存沙盒 Documents/Photos/ 下（保留 EXIF），
// 元数据（参数 + 每张照片自己的调节设置）存同目录 photos.json。
// 不把大图塞 UserDefaults。

struct PhotoEXIF: Codable {
    var brand: String? = nil      // Xiaomi / Apple
    var model: String? = nil      // 机型
    var lens: String? = nil       // 镜头
    var focal: String? = nil      // 240mm
    var aperture: String? = nil   // f/2.5
    var shutter: String? = nil    // 1/392s
    var iso: String? = nil        // ISO50
    var date: String? = nil       // 2025-01-02 03:04
    var size: String? = nil       // 4000×3000
}

struct CustomPhotoParam: Codable, Identifiable {
    var id: UUID = UUID()
    var text: String
    var show: Bool = true
    var fontSize: Double = 9.5
}

struct PhotoSettings: Codable {
    var blur: Double = 28            // 模糊程度 0-60
    var shadowRadius: Double = 24    // 阴影大小 0-60
    var shadowOpacity: Double = 0.45 // 阴影重度 0-1
    var cornerRadius: Double = 16    // 本体圆角 0-40
    var showBrand: Bool = true
    var showModel: Bool = false
    var showFocal: Bool = true
    var showAperture: Bool = true
    var showShutter: Bool = true
    var showISO: Bool = true
    var showLens: Bool = false
    var showDate: Bool = false
    var showSize: Bool = false
    var showBackground: Bool = true  // 旧开关，保留兼容
    var backgroundMode: Int = 0      // 0 底层图片，1 纯色背景，2 不使用（画布=本体大小）
    var backgroundStyle: Int = 0     // 不要底层时底色：0黑 1白 2灰
    var paramPosition: Int = 0       // 参数位置：0照片下方 1照片上方 2图内底部 3图内顶部
    var paramAlignment: Int = 1      // 参数对齐：0左 1中 2右
    var fontSizes: [String: Double] = [:] // 旧版每参数字号，保留兼容
    var brandFontSize: Double = 12 // 第一行（品牌+机型）字号
    var paramFontSize: Double = 9.5 // 第二行（其他参数）字号
    var customParams: [CustomPhotoParam] = [] // 用户自定义参数
    var paramOrder: [String] = [] // 旧版参数排序，已弃用保留兼容
    var customFormat: String = "" // 旧版单框格式，保留兼容
    var customFormatLine1: String = "" // 自定义格式第一行，如 "{品牌} {机型}"
    var customFormatLine2: String = "" // 自定义格式第二行，如 "{焦距} {光圈} {快门} {ISO}"
    var useCustomFormat: Bool = false // 自定义格式开关，关=自动识别参数
    var exportQuality: Int = 0 // 保存画质：0原画PNG 1高JPEG95 2中JPEG80长边2560 3小JPEG70长边1600

    func fontSize(for key: String) -> Double {
        fontSizes[key] ?? ((key == "brand" || key == "model") ? 17 : 13)
    }
}

struct PhotoItem: Codable, Identifiable {
    var id: UUID = UUID()
    var fileName: String
    var videoFileName: String? = nil // 实况图的配对视频文件名
    var createdAt: Date = Date()
    var exif: PhotoEXIF = PhotoEXIF()
    var settings: PhotoSettings = PhotoSettings()
}

// 老元数据缺新字段时用默认值，不要整批解码失败把照片库清掉
extension PhotoSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PhotoSettings()
        blur = try c.decodeIfPresent(Double.self, forKey: .blur) ?? d.blur
        shadowRadius = try c.decodeIfPresent(Double.self, forKey: .shadowRadius) ?? d.shadowRadius
        shadowOpacity = try c.decodeIfPresent(Double.self, forKey: .shadowOpacity) ?? d.shadowOpacity
        cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? d.cornerRadius
        showBrand = try c.decodeIfPresent(Bool.self, forKey: .showBrand) ?? d.showBrand
        showModel = try c.decodeIfPresent(Bool.self, forKey: .showModel) ?? d.showModel
        showFocal = try c.decodeIfPresent(Bool.self, forKey: .showFocal) ?? d.showFocal
        showAperture = try c.decodeIfPresent(Bool.self, forKey: .showAperture) ?? d.showAperture
        showShutter = try c.decodeIfPresent(Bool.self, forKey: .showShutter) ?? d.showShutter
        showISO = try c.decodeIfPresent(Bool.self, forKey: .showISO) ?? d.showISO
        showLens = try c.decodeIfPresent(Bool.self, forKey: .showLens) ?? d.showLens
        showDate = try c.decodeIfPresent(Bool.self, forKey: .showDate) ?? d.showDate
        showSize = try c.decodeIfPresent(Bool.self, forKey: .showSize) ?? d.showSize
        showBackground = try c.decodeIfPresent(Bool.self, forKey: .showBackground) ?? d.showBackground
        backgroundMode = try c.decodeIfPresent(Int.self, forKey: .backgroundMode)
            ?? (showBackground ? 0 : 1)
        backgroundStyle = try c.decodeIfPresent(Int.self, forKey: .backgroundStyle) ?? d.backgroundStyle
        paramPosition = try c.decodeIfPresent(Int.self, forKey: .paramPosition) ?? d.paramPosition
        paramAlignment = try c.decodeIfPresent(Int.self, forKey: .paramAlignment) ?? d.paramAlignment
        fontSizes = try c.decodeIfPresent([String: Double].self, forKey: .fontSizes) ?? d.fontSizes
        brandFontSize = try c.decodeIfPresent(Double.self, forKey: .brandFontSize)
            ?? fontSizes["brand"] ?? d.brandFontSize
        paramFontSize = try c.decodeIfPresent(Double.self, forKey: .paramFontSize)
            ?? fontSizes["focal"] ?? d.paramFontSize
        customParams = try c.decodeIfPresent([CustomPhotoParam].self, forKey: .customParams) ?? d.customParams
        exportQuality = try c.decodeIfPresent(Int.self, forKey: .exportQuality) ?? d.exportQuality
        paramOrder = try c.decodeIfPresent([String].self, forKey: .paramOrder) ?? d.paramOrder
        customFormat = try c.decodeIfPresent(String.self, forKey: .customFormat) ?? d.customFormat
        customFormatLine1 = try c.decodeIfPresent(String.self, forKey: .customFormatLine1) ?? ""
        customFormatLine2 = try c.decodeIfPresent(String.self, forKey: .customFormatLine2) ?? ""
        useCustomFormat = try c.decodeIfPresent(Bool.self, forKey: .useCustomFormat)
            ?? !(customFormatLine1.isEmpty && customFormatLine2.isEmpty && customFormat.isEmpty)
        if customFormatLine1.isEmpty && customFormatLine2.isEmpty && !customFormat.isEmpty {
            let parts = customFormat.split(separator: "\n", maxSplits: 1).map(String.init)
            customFormatLine1 = parts.first ?? ""
            customFormatLine2 = parts.count > 1 ? parts[1] : ""
        }
    }
}

extension PhotoItem {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        fileName = try c.decode(String.self, forKey: .fileName)
        videoFileName = try c.decodeIfPresent(String.self, forKey: .videoFileName)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        exif = try c.decodeIfPresent(PhotoEXIF.self, forKey: .exif) ?? PhotoEXIF()
        settings = try c.decodeIfPresent(PhotoSettings.self, forKey: .settings) ?? PhotoSettings()
    }
}

struct PhotoPreset: Codable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var settings: PhotoSettings
}

final class PhotoStore: ObservableObject {
    @Published private(set) var items: [PhotoItem] = []
    @Published private(set) var presets: [PhotoPreset] = []

    private let dir: URL
    private var metaURL: URL { dir.appendingPathComponent("photos.json") }
    private var presetsURL: URL { dir.appendingPathComponent("presets.json") }
    private let cache = NSCache<NSString, UIImage>()

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = docs.appendingPathComponent("Photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        load()
    }

    private func load() {
        if let data = try? Data(contentsOf: presetsURL),
           let decoded = try? JSONDecoder().decode([PhotoPreset].self, from: data) {
            presets = decoded
        }
        guard let data = try? Data(contentsOf: metaURL),
              let decoded = try? JSONDecoder().decode([PhotoItem].self, from: data) else { return }
        // 文件丢了的条目不显示
        items = decoded.filter { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0.fileName).path) }
    }

    private func savePresets() {
        if let data = try? JSONEncoder().encode(presets) {
            try? data.write(to: presetsURL, options: .atomic)
        }
    }

    func addPreset(name: String, settings: PhotoSettings) {
        presets.append(PhotoPreset(name: name, settings: settings))
        savePresets()
    }

    func deletePreset(id: UUID) {
        presets.removeAll { $0.id == id }
        savePresets()
    }

    func applyPreset(_ preset: PhotoPreset, to itemID: UUID) {
        updateSettings(id: itemID) { $0 = preset.settings }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: metaURL, options: .atomic)
        }
    }

    func fileURL(for item: PhotoItem) -> URL {
        dir.appendingPathComponent(item.fileName)
    }

    func videoURL(for item: PhotoItem) -> URL? {
        guard let videoFileName = item.videoFileName else { return nil }
        return dir.appendingPathComponent(videoFileName)
    }

    /// 导入一张照片的原始数据，自动识别 EXIF。成功返回新条目。
    @discardableResult
    func add(data: Data, videoData: Data? = nil) -> PhotoItem? {
        guard UIImage(data: data) != nil else { return nil }
        let ext = Self.fileExtension(for: data)
        let name = UUID().uuidString + "." + ext
        do {
            try data.write(to: dir.appendingPathComponent(name), options: .atomic)
        } catch {
            return nil
        }
        var item = PhotoItem(fileName: name)
        if let videoData {
            let videoName = UUID().uuidString + ".mov"
            if (try? videoData.write(to: dir.appendingPathComponent(videoName),
                                     options: .atomic)) != nil {
                item.videoFileName = videoName
            }
        }
        item.exif = Self.parseEXIF(data: data)
        items.insert(item, at: 0)
        save()
        return item
    }

    func delete(_ item: PhotoItem) {
        delete(ids: [item.id])
    }

    /// 批量删除
    func delete(ids: Set<UUID>) {
        for item in items where ids.contains(item.id) {
            try? FileManager.default.removeItem(at: fileURL(for: item))
            if let videoURL = videoURL(for: item) {
                try? FileManager.default.removeItem(at: videoURL)
            }
        }
        items.removeAll { ids.contains($0.id) }
        save()
    }

    func updateSettings(id: UUID, _ mutate: (inout PhotoSettings) -> Void) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        mutate(&items[idx].settings)
        save()
    }

    /// 只查缓存不解码，界面渲染时用，避免主线程卡住
    func cachedImage(for item: PhotoItem, maxPixel: Int) -> UIImage? {
        cache.object(forKey: "\(item.id.uuidString)-\(maxPixel)" as NSString)
    }

    /// 下采样取图（带方向校正），网格用小图、详情/导出用大图，避免原图全进内存。
    /// 解码较慢，调用方应放后台线程。
    func image(for item: PhotoItem, maxPixel: Int) -> UIImage? {
        let key = "\(item.id.uuidString)-\(maxPixel)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let src = CGImageSourceCreateWithURL(fileURL(for: item) as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        cache.setObject(img, forKey: key)
        return img
    }

    /// 原图（不下采样），导出用，保证画质不降低。
    func fullImage(for item: PhotoItem) -> UIImage? {
        UIImage(contentsOfFile: fileURL(for: item).path)
    }

    // MARK: EXIF

    private static func fileExtension(for data: Data) -> String {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(src) as String? else { return "jpg" }
        switch type {
        case "public.png": return "png"
        case "public.heic": return "heic"
        case "public.heif": return "heif"
        case "com.compuserve.gif": return "gif"
        default: return "jpg"
        }
    }

    static func parseEXIF(data: Data) -> PhotoEXIF {
        var exif = PhotoEXIF()
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] else {
            return exif
        }
        let tiff = props[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        let ex = props[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]

        exif.brand = clean(tiff[kCGImagePropertyTIFFMake as String] as? String)
        exif.model = clean(tiff[kCGImagePropertyTIFFModel as String] as? String)
        exif.lens = clean(ex[kCGImagePropertyExifLensModel as String] as? String)

        // 焦距优先 35mm 等效（参考图的 240mm 就是等效焦距），没有再用实际焦距
        let focal35 = (ex[kCGImagePropertyExifFocalLenIn35mmFilm as String] as? NSNumber)?.doubleValue
        let focal = (ex[kCGImagePropertyExifFocalLength as String] as? NSNumber)?.doubleValue
        if let f = focal35 ?? focal, f > 0 {
            exif.focal = trimNumber(f) + "mm"
        }
        if let n = (ex[kCGImagePropertyExifFNumber as String] as? NSNumber)?.doubleValue, n > 0 {
            exif.aperture = "f/" + trimNumber(n)
        }
        if let t = (ex[kCGImagePropertyExifExposureTime as String] as? NSNumber)?.doubleValue, t > 0 {
            if t >= 1 {
                exif.shutter = trimNumber(t) + "s"
            } else {
                exif.shutter = "1/\(Int((1.0 / t).rounded()))s"
            }
        }
        if let isos = ex[kCGImagePropertyExifISOSpeedRatings as String] as? [NSNumber], let iso = isos.first {
            exif.iso = "ISO\(iso.intValue)"
        }
        if let raw = ex[kCGImagePropertyExifDateTimeOriginal as String] as? String {
            // "2025:01:02 03:04:05" -> "2025-01-02 03:04"
            let parts = raw.split(separator: " ")
            if parts.count == 2 {
                let day = parts[0].replacingOccurrences(of: ":", with: "-")
                let time = String(parts[1].prefix(5))
                exif.date = "\(day) \(time)"
            } else {
                exif.date = clean(raw)
            }
        }
        var w = (props[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue ?? 0
        var h = (props[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue ?? 0
        // 竖拍时 EXIF 像素宽高是旋转前的，方向 5-8 要对调
        let orientation = (props[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? 1
        if (5...8).contains(orientation) { swap(&w, &h) }
        if w > 0 && h > 0 {
            exif.size = "\(w)×\(h)"
        }
        return exif
    }

    private static func clean(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    /// 240.0 -> "240"，2.5 -> "2.5"，1.50 -> "1.5"
    private static func trimNumber(_ v: Double) -> String {
        if abs(v - v.rounded()) < 0.01 { return "\(Int(v.rounded()))" }
        var s = String(format: "%.2f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
}
