import UIKit
import ImageIO

/// 2026-12-07（用户定）：整图皮肤——一张图铺满整个键盘（候选栏 + 按键区），键面磨砂半透明，按键颜色自动取，
/// 回车键用一个从图里取的强调色。两个滑块：键面不透明度、磨砂模糊程度。
/// 这个文件主程序和键盘都编（主程序存照片、显示尺寸说明；键盘读照片）。键盘上怎么画在 Skin.swift（SkinStore.photoLook）。
///
/// 图从哪来：
///   - 「我的照片」（id "photo"）：主程序里用户选的一张照片，存在 App Group 容器的 skin_photo.jpg；
///     键盘要「允许完全访问」才读得到容器，读到后复制一份到键盘自己的 Caches（同导入词库的做法），以后照用。
///     只有一张：深色模式下键盘自动压暗，键面换成深色半透明。
///   - 内置整图皮肤（id "photo_<名字>"，以后加）：扩展资源里 skin_photo_<名字>_light.jpg / _dark.jpg（或 .png），
///     浅深两张；缺深色那张就用浅色那张自动压暗。在 SkinCatalog.builtInPhotos 里加一行即可。
enum PhotoSkin {
    static let userId = "photo"
    static let userName = "我的照片"
    static let fileName = "skin_photo.jpg"
    /// 主程序存图的上限：最长边 2860 px（Duo 内屏键盘宽），短边不限；太大的图先缩
    static let maxSide: CGFloat = 2860

    static let sizeHint = "建议用横向长图：iPhone 1320×960 像素，iPad 2752×1000 像素，折叠屏内屏 2860×1000 像素。图片按键盘大小居中裁切、铺满，主体请放在中间，离四边至少 80 像素。深色模式下自动压暗。"

    static func isPhoto(_ id: String) -> Bool { id == userId || id.hasPrefix("photo_") }

    /// App Group 容器里的用户照片
    static var groupURL: URL? { ImportDict.containerURL?.appendingPathComponent(fileName) }

    // MARK: 设置（键面不透明度 0.15～0.9，默认 0.5；模糊 0～1，默认 0.6）
    static var keyAlpha: Double {
        get { let v = NqPrefs.p.object(forKey: "photoKeyAlpha") == nil ? 0.5 : NqPrefs.p.double(forKey: "photoKeyAlpha"); return min(0.9, max(0.15, v)) }
        set { NqPrefs.p.set(min(0.9, max(0.15, newValue)), forKey: "photoKeyAlpha") }
    }
    static var blur: Double {
        get { let v = NqPrefs.p.object(forKey: "photoBlur") == nil ? 0.6 : NqPrefs.p.double(forKey: "photoBlur"); return min(1, max(0, v)) }
        set { NqPrefs.p.set(min(1, max(0, newValue)), forKey: "photoBlur") }
    }
    /// 换了照片就变（键盘据此重读、重新复制）
    static var stamp: Double {
        get { NqPrefs.p.double(forKey: "photoStamp") }
        set { NqPrefs.p.set(newValue, forKey: "photoStamp") }
    }

    // MARK: 主程序
    static var hasUserPhoto: Bool { groupURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    /// 存用户选的照片：最长边缩到 maxSide 以内，JPEG 0.9。成功 = true
    @discardableResult
    static func save(_ image: UIImage) -> Bool {
        guard let url = groupURL else { return false }
        let s = image.size
        guard s.width > 0, s.height > 0 else { return false }
        let k = min(1, maxSide / (max(s.width, s.height) * image.scale))
        let px = CGSize(width: (s.width * image.scale * k).rounded(), height: (s.height * image.scale * k).rounded())
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1; fmt.opaque = true
        let out = UIGraphicsImageRenderer(size: px, format: fmt).image { _ in image.draw(in: CGRect(origin: .zero, size: px)) }
        guard let d = out.jpegData(compressionQuality: 0.9) else { return false }
        do { try d.write(to: url, options: .atomic) } catch { return false }
        stamp = Date().timeIntervalSince1970
        return true
    }

    static func removeUserPhoto() {
        if let u = groupURL { try? FileManager.default.removeItem(at: u) }
        stamp = Date().timeIntervalSince1970
    }

    // MARK: 键盘
    /// 键盘自己的副本（Caches/skin_photo.jpg）
    static var localURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent(fileName)
    }

    /// 键盘：图的文件。用户照片：能读 App Group（完全访问）时按 stamp 同步一份到本地；读不到就用上次的副本
    static func source(id: String, dark: Bool) -> (url: URL, needsDim: Bool)? {
        let fm = FileManager.default
        if id == userId {
            guard let local = localURL else { return nil }
            if SharedPrefs.groupAllowed, let g = groupURL {
                let syncedKey = "photoStampLocal"
                let synced = UserDefaults.standard.double(forKey: syncedKey)
                if fm.fileExists(atPath: g.path) {
                    if synced != stamp || !fm.fileExists(atPath: local.path) {
                        let tmp = local.appendingPathExtension("tmp")
                        try? fm.removeItem(at: tmp)
                        if (try? fm.copyItem(at: g, to: tmp)) != nil {
                            try? fm.removeItem(at: local)
                            try? fm.moveItem(at: tmp, to: local)
                            UserDefaults.standard.set(stamp, forKey: syncedKey)
                        }
                    }
                } else {
                    try? fm.removeItem(at: local)          // 主程序里移除了照片
                    UserDefaults.standard.set(stamp, forKey: syncedKey)
                }
            }
            return fm.fileExists(atPath: local.path) ? (local, dark) : nil
        }
        func file(_ name: String) -> URL? {
            (Bundle.main.path(forResource: name, ofType: "jpg") ?? Bundle.main.path(forResource: name, ofType: "png")).map { URL(fileURLWithPath: $0) }
        }
        // 2026-12-07（用户补了 iPad / Duo 两套）：先找本机型那张（_ipad / _fold），没有就用 iPhone 那张
        func bundled(_ v: String) -> URL? {
            let base = "skin_\(id)_\(v)"
            if let f = formSuffix, let u = file(base + f) { return u }
            return file(base)
        }
        if dark, let u = bundled("dark") { return (u, false) }
        if let u = bundled("light") { return (u, dark) }
        return nil
    }

    /// 本机用哪一套内置图：nil = iPhone（1320×960）；"_ipad"（2752×1000）；"_fold" = 折叠屏内屏（2860×1000）。
    /// 按屏幕点数判断，不靠机型名：内屏长边 ≤ 960 pt、短边 ≥ 600 pt（Duo 内屏 951×669）算折叠屏；其余 iPad 算 iPad；
    /// 外屏（466×678）和 iPhone 都是 iPhone 那套
    static var formSuffix: String? {
        let b = UIScreen.main.bounds.size
        let long = max(b.width, b.height), short = min(b.width, b.height)
        if short >= 600 && long <= 960 { return "_fold" }
        if UIDevice.current.userInterfaceIdiom == .pad { return "_ipad" }
        return nil
    }

    /// 按最长边 maxPixel 解码（ImageIO 缩略，不整张解大图）；同时总像素不超过 maxArea（键盘扩展内存紧：240 万像素 ≈ 9.6 MB）
    static func decode(_ url: URL, maxPixel: Int, maxArea: Double = 2_400_000) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        var side = Double(maxPixel)
        if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let pw = props[kCGImagePropertyPixelWidth] as? Int, let ph = props[kCGImagePropertyPixelHeight] as? Int, pw > 0, ph > 0 {
            let long = Double(max(pw, ph)), short = Double(min(pw, ph))
            side = min(side, long)
            if side * (short / long) * side > maxArea { side = (maxArea * long / short).squareRoot() }
        }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: max(64, Int(side)),
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }
}
