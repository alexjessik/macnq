import UIKit
import ImageIO

/// 2026-12-07（用户定）：整圖皮膚——一張圖鋪滿整個鍵盤（候選欄 + 按鍵區），鍵面磨砂半透明，按鍵顏色自動取，
/// 回車鍵用一個從圖裏取的強調色。兩個滑塊：鍵面不透明度、磨砂模糊程度。
/// 這個文件主程式和鍵盤都編（主程式存照片、顯示尺寸說明；鍵盤讀照片）。鍵盤上怎麼畫在 Skin.swift（SkinStore.photoLook）。
///
/// 圖從哪來：
///   - 「我的照片」（id "photo"）：主程式裏用户選的一張照片，存在 App Group 容器的 skin_photo.jpg；
///     鍵盤要「允許完全取用」才讀得到容器，讀到後複製一份到鍵盤自己的 Caches（同導入詞庫的做法），以後照用。
///     只有一張：深色模式下鍵盤自動壓暗，鍵面換成深色半透明。
///   - 內置整圖皮膚（id "photo_<名字>"，以後加）：擴展資源裏 skin_photo_<名字>_light.jpg / _dark.jpg（或 .png），
///     淺深兩張；缺深色那張就用淺色那張自動壓暗。在 SkinCatalog.builtInPhotos 裏加一行即可。
enum PhotoSkin {
    static let userId = "photo"
    static let userName = "我的照片"
    static let fileName = "skin_photo.jpg"
    /// 主程式存圖的上限：最長邊 2860 px（Duo 內屏鍵盤寬），短邊不限；太大的圖先縮
    static let maxSide: CGFloat = 2860

    static let sizeHint = "建議用橫向長圖：iPhone 1320×960 像素，iPad 2752×1000 像素，摺疊屏內屏 2860×1000 像素。圖片按鍵盤大小居中裁切、鋪滿，主體請放在中間，離四邊至少 80 像素。深色模式下自動壓暗。"

    static func isPhoto(_ id: String) -> Bool { id == userId || id.hasPrefix("photo_") }

    /// App Group 容器裏的用户照片
    static var groupURL: URL? { ImportDict.containerURL?.appendingPathComponent(fileName) }

    // MARK: 設定（鍵面不透明度 0.15～0.9，預設 0.5；模糊 0～1，預設 0.6）
    static var keyAlpha: Double {
        get { let v = NqPrefs.p.object(forKey: "photoKeyAlpha") == nil ? 0.5 : NqPrefs.p.double(forKey: "photoKeyAlpha"); return min(0.9, max(0.15, v)) }
        set { NqPrefs.p.set(min(0.9, max(0.15, newValue)), forKey: "photoKeyAlpha") }
    }
    static var blur: Double {
        get { let v = NqPrefs.p.object(forKey: "photoBlur") == nil ? 0.6 : NqPrefs.p.double(forKey: "photoBlur"); return min(1, max(0, v)) }
        set { NqPrefs.p.set(min(1, max(0, newValue)), forKey: "photoBlur") }
    }
    /// 換了照片就變（鍵盤據此重讀、重新複製）
    static var stamp: Double {
        get { NqPrefs.p.double(forKey: "photoStamp") }
        set { NqPrefs.p.set(newValue, forKey: "photoStamp") }
    }

    // MARK: 主程式
    static var hasUserPhoto: Bool { groupURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    /// 存用户選的照片：最長邊縮到 maxSide 以內，JPEG 0.9。成功 = true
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

    // MARK: 鍵盤
    /// 鍵盤自己的副本（Caches/skin_photo.jpg）
    static var localURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent(fileName)
    }

    /// 鍵盤：圖的文件。用户照片：能讀 App Group（完全取用）時按 stamp 同步一份到本地；讀不到就用上次的副本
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
                    try? fm.removeItem(at: local)          // 主程式裏移除了照片
                    UserDefaults.standard.set(stamp, forKey: syncedKey)
                }
            }
            return fm.fileExists(atPath: local.path) ? (local, dark) : nil
        }
        func file(_ name: String) -> URL? {
            (Bundle.main.path(forResource: name, ofType: "jpg") ?? Bundle.main.path(forResource: name, ofType: "png")).map { URL(fileURLWithPath: $0) }
        }
        // 2026-12-07（用户補了 iPad / Duo 兩套）：先找本機型那張（_ipad / _fold），沒有就用 iPhone 那張
        func bundled(_ v: String) -> URL? {
            let base = "skin_\(id)_\(v)"
            if let f = formSuffix, let u = file(base + f) { return u }
            return file(base)
        }
        if dark, let u = bundled("dark") { return (u, false) }
        if let u = bundled("light") { return (u, dark) }
        return nil
    }

    /// 本機用哪一套內置圖：nil = iPhone（1320×960）；"_ipad"（2752×1000）；"_fold" = 摺疊屏內屏（2860×1000）。
    /// 按螢幕點數判斷，不靠機型名：內屏長邊 ≤ 960 pt、短邊 ≥ 600 pt（Duo 內屏 951×669）算摺疊屏；其餘 iPad 算 iPad；
    /// 外屏（466×678）和 iPhone 都是 iPhone 那套
    static var formSuffix: String? {
        let b = UIScreen.main.bounds.size
        let long = max(b.width, b.height), short = min(b.width, b.height)
        if short >= 600 && long <= 960 { return "_fold" }
        if UIDevice.current.userInterfaceIdiom == .pad { return "_ipad" }
        return nil
    }

    /// 按最長邊 maxPixel 解碼（ImageIO 縮略，不整張解大圖）；同時總像素不超過 maxArea（鍵盤擴展內存緊：240 萬像素 ≈ 9.6 MB）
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
