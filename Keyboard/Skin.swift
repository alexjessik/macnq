import UIKit
import ImageIO
import CoreImage

/// 1.0.1 皮膚框架（交接說明 三 E）：把 skin_<id>.json 描述的圖貼到鍵盤上。格式見 Keyboard/SkinManifest.swift。
/// - 預設「無」（NqPrefs.skinPack == ""）：look(dark:) 返回 nil，鍵盤的每一處都走原來的代碼，界面完全不變。
/// - 內置皮膚在鍵盤擴展資源裏（Bundle.main = 擴展），不需要完全訪問。
/// - 圖片用 UIImage(contentsOfFile:) 讀（不進系統的 imageNamed 緩存），讀過的放 SkinStore 的緩存；
///   鍵盤收起釋放界面時（UIRelease：KeyboardViewController.releaseUI）調 release() 一起放掉，下次出現再讀。
/// - 候選欄左上「青」字標誌不隨皮膚變（候選欄仍按原來的主題上色，皮膚只在它下面墊一張背景圖）。
/// - 圖按 @3x 讀；鍵面九宮格拉伸（四角 10pt），空格左右 32pt 可拉、中間畫不拉；九宮格佈局每鍵一張圖只是預留（SkinVariant.t9Keys，現在不顯示）。
/// build-59 字母鍵每鍵一張圖（木棉起）：圖已按螢幕倍率解碼好；corner = 花所在的角（鍵比例和圖不同時以這個角為錨點裁切）
final class SkinLetterArt {
    let image: UIImage
    let top: Bool, right: Bool
    /// build-60（用户 2026-11-22）：九宮格 2～9 用的「只有花」的透明圖：疊在 letterTile 鍵面上，按鍵高縮放、貼花所在的角（不鋪滿）
    /// build-60 四改：全鍵盤每鍵圖也在讀入時摳成「只有花」的透明圖（overlay），和九宮格一樣疊在 letterTile 上
    let overlay: Bool
    /// build-60 四改：花（不透明部分）在圖裏的範圍（0～1，左上為 0），用來和字母保持距離
    let box: CGRect
    /// build-60 六改（用户 2026-11-22 15:56）：overlay 圖高 = 鍵高 × scale；九宮格角花 1.5（花約佔鍵高 39%），全鍵盤 1
    let scale: CGFloat
    init(image: UIImage, top: Bool, right: Bool, overlay: Bool = false, box: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), scale: CGFloat = 1) {
        self.image = image; self.top = top; self.right = right; self.overlay = overlay; self.box = box; self.scale = scale
    }

    /// overlay：按鍵高等比縮放（圖高 = 鍵高 × f），貼花所在的角；否則等比鋪滿（aspect fill），錨在花所在的角
    func frame(in b: CGRect, factor f: CGFloat = 1) -> CGRect {
        let iw = image.size.width, ih = image.size.height
        guard iw > 0, ih > 0, b.width > 0, b.height > 0 else { return b }
        let k = (overlay ? b.height / ih * scale : max(b.width / iw, b.height / ih)) * f
        let w = iw * k, h = ih * k
        return CGRect(x: right ? b.maxX - w : b.minX, y: top ? b.minY : b.maxY - h, width: w, height: h)
    }

    /// build-60 四改（用户 2026-11-22）：花按鍵高等比縮放、貼住原來的角；花和字母的字形框至少留 gap（4pt），
    /// 放不下就再縮小（每次 ×0.92，最小到原來的 0.35）。letter = 字母字形在鍵裏的範圍（nil = 不避讓）
    func frame(in b: CGRect, avoiding letter: CGRect?, gap: CGFloat = 4) -> CGRect {
        var f: CGFloat = 1
        var r = frame(in: b, factor: f)
        guard overlay, let letter, !letter.isEmpty else { return r }
        func flower(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX + box.minX * r.width, y: r.minY + box.minY * r.height, width: box.width * r.width, height: box.height * r.height)
        }
        while f > 0.35 && flower(r).insetBy(dx: -gap, dy: -gap).intersects(letter) {
            f *= 0.92
            r = frame(in: b, factor: f)
        }
        return r
    }
}

/// 2026-12-07 整圖皮膚（PhotoSkin）：一張圖鋪滿鍵盤，鍵面半透明 + 磨砂（鍵下面墊同一張圖的模糊版，按鍵形狀裁出來，
/// 見 KeyboardViewController.updatePhotoFrost）。顏色都由深淺模式定：淺 = 白色半透明鍵面、黑字；深 = 深灰半透明鍵面、白字（圖同時壓暗）
final class PhotoLook {
    let background: UIImage          // 整張圖（深色已壓暗），按鍵盤大小等比鋪滿、居中裁切
    let frost: UIImage?              // 模糊版（同比例、小尺寸），模糊為 0 時 nil
    let accent: UIColor              // 回車鍵（從圖裏取的最鮮明的顏色，調到白字看得清）
    init(background: UIImage, frost: UIImage?, accent: UIColor) { self.background = background; self.frost = frost; self.accent = accent }
}

struct SkinLook {
    let id: String
    var photo: PhotoLook?            // 2026-12-07：整圖皮膚；nil = 普通皮膚
    var letterKeys: [Character: SkinLetterArt] = [:]   // build-59：每鍵圖（小寫字母 → 圖）；空 = 全用 letterTile（竹熊等）
    var t9Flowers: [Int: SkinLetterArt] = [:]          // build-60：九宮格 2～9 的角花（skin_<id>_t9_<d>_<light|dark>.png，透明底）；空 = 不加
    var keyboardBg: UIImage?
    var candBarBg: UIImage?
    var spaceKey: UIImage?
    var returnKey: UIImage?
    var letterTile: UIImage?
    var funcTile: UIImage?
    var pressedKey: UIImage?
    var spaceFill: UIColor?       // 空格底色 = 空格圖左邊緣中點的顏色（畫師：左右兩邊是純色），先鋪滿整個鍵
    var spaceArt: ClosedRange<CGFloat> = 0...1   // 空格圖裏畫的橫向範圍（兩邊和 spaceFill 一樣的純色列不算）
    var letterColor: UIColor?     // 字母鍵鍵面中心的顏色：主題裏用到「鍵色」的地方（放大預覽、長按條等）跟皮膚走
    var funcColor: UIColor?       // 功能鍵鍵面中心的顏色：九宮格左欄等用「功能鍵色」的地方跟皮膚走
    var pressed: UIColor?
    var keyText: UIColor?
    var keyboardColor: UIColor?   // build-60：鍵盤底純色（沒有 keyboardBg 圖時用）
    var spaceHideName = false     // build-60 二改：空格畫出來時藏輸入法名字（木棉）；竹熊照常顯示

    /// 按鍵區用的配色：按下高亮色、按鍵文字色換成皮膚的；鍵面圖由 KeyboardView 貼（skinLetter / skinFunc / skinPressed）；缺的部件保持原主題。
    /// 底色（background）、候選欄（bar）、強調色等不動——候選欄、面板、「青」標誌都照原來的主題。
    func keyTheme(_ base: Theme) -> Theme {
        var t = base
        if let c = letterColor { t.key = c }
        if let c = funcColor { t.special = c }
        if let c = pressed { t.keyPressed = c }
        if let c = keyText { t.keyText = c }
        if let p = photo {
            t.shadow = .clear                       // 半透明鍵面不畫陰影（陰影會從鍵面透出來，顯髒）
            t.accent = p.accent; t.accentText = .white
        }
        return t
    }
}

final class SkinStore {
    static let shared = SkinStore()
    private var manifests: [String: SkinManifest] = [:]
    private var images: [String: UIImage] = [:]
    private var looks: [String: SkinLook] = [:]

    private var currentId = ""

    /// 現在選的皮膚，nil = 無（預設）。scale = 螢幕倍率（每鍵圖按它解碼）
    func look(dark: Bool, scale: CGFloat = 3) -> SkinLook? {
        let id = SkinCatalog.normalized(NqPrefs.skinPack)
        if id != currentId { release(); currentId = id }     // build-59：換皮膚（含換成「無」）時放掉上一套的圖
        guard !id.isEmpty else { return nil }
        if PhotoSkin.isPhoto(id) {
            let key = id + (dark ? "|d" : "|l") + "|\(PhotoSkin.stamp)|\(PhotoSkin.keyAlpha)|\(PhotoSkin.blur)|\(PhotoSkin.formSuffix ?? "")"   // 摺疊屏開合換圖
            if let l = looks[key] { return l }
            looks = looks.filter { !$0.key.hasPrefix(id + "|") }       // 只留一套（整圖大，深淺切換時放掉另一套）
            guard let l = photoLook(id: id, dark: dark, scale: scale) else { return nil }
            looks[key] = l
            return l
        }
        let key = id + (dark ? "|d" : "|l") + "|\(Int(scale))"
        if let l = looks[key] { return l }
        guard let m = manifest(id) else { return nil }
        let v = m.variant(dark: dark)
        func img(_ p: SkinPart) -> UIImage? {
            guard let i = v.images[p].flatMap(image) else { return nil }
            switch p {
            case .keyboardBg, .candBarBg: return i
            case .spaceKey: return i          // 不拉：按比例放在鍵中間，兩邊用圖左邊緣的純色補（spaceFill）
            default:
                let s = min(10, i.size.width / 2 - 1, i.size.height / 2 - 1)
                return i.resizableImage(withCapInsets: UIEdgeInsets(top: s, left: s, bottom: s, right: s), resizingMode: .stretch)
            }
        }
        func color(_ c: SkinRGBA?) -> UIColor? { c.map { UIColor(red: $0.r, green: $0.g, blue: $0.b, alpha: $0.a) } }
        // build-74（用户 2026-11-30）：空格不再自成一色——摳掉空格圖的底色（以左邊緣中點為準）只留畫，疊在功能鍵（中/英）鍵面上
        let spaceRaw = img(.spaceKey)
        let spaceArtOnly: UIImage? = spaceRaw.flatMap { r in
            r.cgImage.flatMap { SkinStore.knockOut($0, refX: 0.01) }.map { UIImage(cgImage: $0, scale: r.scale, orientation: .up) }
        }
        let l = SkinLook(id: id, keyboardBg: img(.keyboardBg), candBarBg: img(.candBarBg), spaceKey: spaceArtOnly ?? spaceRaw,
                         returnKey: img(.returnKey), letterTile: img(.letterTile), funcTile: img(.funcTile), pressedKey: img(.pressedKey), 
                         spaceFill: spaceRaw.flatMap { SkinStore.pixel($0, 0.01, 0.5) },
                         spaceArt: spaceRaw.flatMap { SkinStore.artRange($0) } ?? 0...1,
                         letterColor: img(.letterTile).flatMap { SkinStore.pixel($0, 0.5, 0.5) },
                         funcColor: img(.funcTile).flatMap { SkinStore.pixel($0, 0.5, 0.5) },
                         pressed: color(v.pressed), keyText: color(v.keyText), keyboardColor: color(v.keyboardColor))
        var l2 = l
        l2.spaceHideName = m.spaceHideName
        l2.letterKeys = letterArts(id: id, dark: dark, scale: scale)
        l2.t9Flowers = t9Arts(id: id, dark: dark, scale: scale)
        looks[key] = l2
        return l2
    }

    /// build-59：每鍵圖。按螢幕倍率解碼一次（ImageIO 縮到 126 px × scale / 3 高，解碼後緩存），不進 images 緩存
    /// build-60（用户 2026-11-22 14:18）：九宮格 2～9 鍵的角花。木棉的圖是從 a d g j m p t w 的每鍵圖裏摳出來的花（透明底），
    /// 疊在九宮格鍵面（letterTile）上；按螢幕倍率解碼，同 letterArts
    private func t9Arts(id: String, dark: Bool, scale: CGFloat) -> [Int: SkinLetterArt] {
        var out: [Int: SkinLetterArt] = [:]
        let s = max(1, min(3, scale))
        for d in 2...9 {
            let name = "skin_\(id)_t9_\(d)_\(dark ? "dark" : "light")"
            guard let p = Bundle.main.path(forResource: name, ofType: "png"),
                  let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                  let pw = props[kCGImagePropertyPixelWidth] as? Int, let ph = props[kCGImagePropertyPixelHeight] as? Int,
                  pw > 0, ph > 0 else { continue }
            let maxPx = Int((CGFloat(max(pw, ph)) * s / 3).rounded())
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceThumbnailMaxPixelSize: maxPx,
                                         kCGImageSourceCreateThumbnailWithTransform: true,
                                         kCGImageSourceShouldCacheImmediately: true]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { continue }
            let c = Self.alphaCorner(cg)
            out[d] = SkinLetterArt(image: UIImage(cgImage: cg, scale: s, orientation: .up), top: c.top, right: c.right, overlay: true,
                                   box: Self.alphaBox(cg), scale: 1.5)
        }
        return out
    }

    /// build-60 四改：每鍵圖 → 只有花的透明圖。和鍵面中心顏色差 ≤18 的像素全透明、≥48 全不透明、中間漸變；
    /// 四邊各 4 px（@3x）的一圈（鍵面圓角、陰影）全透明
    /// refX：底色取樣點的橫向位置（0～1，豎向取中點）；默認 0.5 = 鍵中心（每鍵圖），空格圖用 0.01（畫在中間、兩邊是純底色）
    static func knockOut(_ cg: CGImage, refX: CGFloat = 0.5) -> CGImage? {
        let w = cg.width, h = cg.height
        guard w > 8, h > 8 else { return nil }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let c0 = ((h / 2) * w + min(w - 1, max(0, Int(CGFloat(w) * refX)))) * 4
        let ref = (Int(px[c0]), Int(px[c0 + 1]), Int(px[c0 + 2]))
        let band = max(1, Int((4 * CGFloat(w) / 96).rounded()))
        for y in 0..<h { for x in 0..<w {
            let o = (y * w + x) * 4
            let k: Double
            if x < band || y < band || x >= w - band || y >= h - band { k = 0 }
            else {
                let a = Int(px[o + 3])
                if a == 0 { continue }
                // 預乘顏色還原後比較
                let r = Int(px[o]) * 255 / a, g = Int(px[o + 1]) * 255 / a, b = Int(px[o + 2]) * 255 / a
                let d = abs(r - ref.0) + abs(g - ref.1) + abs(b - ref.2)
                k = min(1, max(0, Double(d - 18) / 30))
            }
            if k < 1 { for i in 0..<4 { px[o + i] = UInt8(Double(px[o + i]) * k) } }
        } }
        return ctx.makeImage()
    }

    /// 透明底圖裏不透明部分（alpha > 128）的範圍（0～1，左上為 0）；沒有 = 整張
    static func alphaBox(_ cg: CGImage) -> CGRect {
        let w = cg.width, h = cg.height
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        guard w > 1, h > 1 else { return whole }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return whole }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))      // 內存裏第 0 行 = 圖的最上一行
        var x0 = w, y0 = h, x1 = -1, y1 = -1
        for y in 0..<h { for x in 0..<w where px[(y * w + x) * 4 + 3] > 128 {
            x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
        } }
        guard x1 >= x0, y1 >= y0 else { return whole }
        return CGRect(x: CGFloat(x0) / CGFloat(w), y: CGFloat(y0) / CGFloat(h),
                      width: CGFloat(x1 - x0 + 1) / CGFloat(w), height: CGFloat(y1 - y0 + 1) / CGFloat(h))
    }

    /// 透明底的花圖：花（不透明像素）多在哪個角
    static func alphaCorner(_ cg: CGImage) -> (top: Bool, right: Bool) {
        let w = cg.width, h = cg.height
        guard w > 1, h > 1 else { return (true, true) }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (true, true) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var top = 0, bottom = 0, left = 0, right = 0
        for y in 0..<h { for x in 0..<w {
            let a = Int(px[(y * w + x) * 4 + 3])
            if y < h / 2 { top += a } else { bottom += a }
            if x < w / 2 { left += a } else { right += a }
        } }
        return (top >= bottom, right >= left)
    }

    private func letterArts(id: String, dark: Bool, scale: CGFloat) -> [Character: SkinLetterArt] {
        var out: [Character: SkinLetterArt] = [:]
        let s = max(1, min(3, scale))
        for c in SkinManifest.letters {
            let name = (SkinManifest.letterKeyFile(id: id, letter: c, dark: dark) as NSString).deletingPathExtension
            guard let p = Bundle.main.path(forResource: name, ofType: "png"),
                  let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                  let pw = props[kCGImagePropertyPixelWidth] as? Int, let ph = props[kCGImagePropertyPixelHeight] as? Int,
                  pw > 0, ph > 0 else { continue }
            let maxPx = Int((CGFloat(max(pw, ph)) * s / 3).rounded())
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceThumbnailMaxPixelSize: maxPx,
                                         kCGImageSourceCreateThumbnailWithTransform: true,
                                         kCGImageSourceShouldCacheImmediately: true]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { continue }
            let corner = Self.flowerCorner(cg)
            // build-60 四改：摳掉鍵面底色和四邊，只留花（透明底），疊在 letterTile 上按鍵高縮放——iPad 鍵寬矮時花不再被放大壓到字母
            guard let fl = Self.knockOut(cg) else { continue }
            out[c] = SkinLetterArt(image: UIImage(cgImage: fl, scale: s, orientation: .up), top: corner.top, right: corner.right, overlay: true,
                                   box: Self.alphaBox(fl))
        }
        return out
    }

    /// 花在哪個角：四個角各取 1/3 × 1/3 的塊，和鍵面中心顏色差得最多的那個（畫師：右上或右下）
    static func flowerCorner(_ cg: CGImage) -> (top: Bool, right: Bool) {
        let w = cg.width, h = cg.height
        guard w > 3, h > 3 else { return (true, true) }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (true, true) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))      // 內存裏第 0 行 = 圖的最上一行
        let c0 = ((h / 2) * w + w / 2) * 4
        let ref = (Int(px[c0]), Int(px[c0 + 1]), Int(px[c0 + 2]))
        func score(_ x0: Int, _ y0: Int) -> Int {
            var t = 0
            for y in stride(from: y0, to: y0 + h / 3, by: 1) {
                for x in stride(from: x0, to: x0 + w / 3, by: 1) {
                    let o = (y * w + x) * 4
                    if px[o + 3] < 200 { continue }
                    t += abs(Int(px[o]) - ref.0) + abs(Int(px[o + 1]) - ref.1) + abs(Int(px[o + 2]) - ref.2)
                }
            }
            return t
        }
        let cs: [(Bool, Bool, Int)] = [(true, true, score(w - w / 3, 0)), (false, true, score(w - w / 3, h - h / 3)),
                                       (true, false, score(0, 0)), (false, false, score(0, h - h / 3))]
        let best = cs.max { $0.2 < $1.2 }!
        return (best.0, best.1)
    }


    /// 圖裏「畫」的橫向範圍：從兩邊往裏找第一列和左邊緣中點顏色差得多的像素（透明不算）
    static func artRange(_ i: UIImage) -> ClosedRange<CGFloat>? {
        guard let cg = i.cgImage, cg.width > 2, cg.height > 0 else { return nil }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let r0 = (h / 2) * w * 4
        let ref = (Int(px[r0]), Int(px[r0 + 1]), Int(px[r0 + 2]))
        func differs(_ x: Int) -> Bool {
            for y in stride(from: 0, to: h, by: 2) {
                let o = (y * w + x) * 4
                // build-60：圓角抗鋸齒的半透明像素（預乘後顏色變暗）不算畫——竹熊空格圖四角 alpha 81～128 曾被當成畫，
                // 畫的範圍成了整張圖寬，iPhone 豎屏空格放不下就把熊貓藏了（build 58/59 迴歸）
                if px[o + 3] < 250 { continue }
                if abs(Int(px[o]) - ref.0) + abs(Int(px[o + 1]) - ref.1) + abs(Int(px[o + 2]) - ref.2) > 24 { return true }
            }
            return false
        }
        guard let lo = (0..<w).first(where: differs), let hi = (0..<w).reversed().first(where: differs) else { return nil }
        return CGFloat(lo) / CGFloat(w)...CGFloat(hi + 1) / CGFloat(w)
    }

    /// 圖上 (fx, fy)（0～1，左上為 0）處的顏色（讀一個像素）
    static func pixel(_ i: UIImage, _ fx: CGFloat, _ fy: CGFloat) -> UIColor? {
        guard let cg = i.cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let x = min(cg.width - 1, Int(CGFloat(cg.width) * fx)), y = min(cg.height - 1, Int(CGFloat(cg.height) * fy))
        ctx.draw(cg, in: CGRect(x: -CGFloat(x), y: -CGFloat(cg.height - 1 - y), width: CGFloat(cg.width), height: CGFloat(cg.height)))
        let a = CGFloat(px[3]) / 255
        guard a > 0 else { return nil }
        return UIColor(red: CGFloat(px[0]) / 255 / a, green: CGFloat(px[1]) / 255 / a, blue: CGFloat(px[2]) / 255 / a, alpha: a)
    }

    // MARK: 整圖皮膚
    /// 讀圖（最長邊 = 螢幕最長邊像素，最多 2900）→ 深色壓暗 → 模糊版（1/4 尺寸）→ 強調色。鍵面顏色按深淺模式和不透明度設定
    private func photoLook(id: String, dark: Bool, scale: CGFloat) -> SkinLook? {
        guard let src = PhotoSkin.source(id: id, dark: dark) else { return nil }
        let screen = UIScreen.main.nativeBounds.size
        let maxPx = Int(min(2900, max(screen.width, screen.height)))
        guard var cg = PhotoSkin.decode(src.url, maxPixel: maxPx) else { return nil }
        if src.needsDim, let d = Self.dimmed(cg, alpha: 0.42) { cg = d }
        let s = max(1, min(3, scale))
        let bg = UIImage(cgImage: cg, scale: s, orientation: .up)
        let blur = PhotoSkin.blur
        let frost: UIImage? = blur > 0.01 ? Self.blurred(cg, amount: blur).map { UIImage(cgImage: $0, scale: 1, orientation: .up) } : nil
        let accent = Self.accentColor(cg)
        let a = CGFloat(PhotoSkin.keyAlpha)
        var l = SkinLook(id: id)
        l.photo = PhotoLook(background: bg, frost: frost, accent: accent)
        if dark {
            l.letterColor = UIColor(white: 0.16, alpha: a)
            l.funcColor = UIColor(white: 0.30, alpha: min(0.95, a + 0.1))
            l.pressed = UIColor(white: 0.42, alpha: min(0.95, a + 0.25))
            l.keyText = .white
        } else {
            l.letterColor = UIColor(white: 1, alpha: a)
            l.funcColor = UIColor(white: 0.80, alpha: min(0.95, a + 0.1))
            l.pressed = UIColor(white: 0.70, alpha: min(0.95, a + 0.25))
            l.keyText = .black
        }
        return l
    }

    /// 蓋一層黑（深色模式用）
    static func dimmed(_ cg: CGImage, alpha: CGFloat) -> CGImage? {
        let w = cg.width, h = cg.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let r = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.draw(cg, in: r)
        ctx.setFillColor(UIColor.black.withAlphaComponent(alpha).cgColor)
        ctx.fill(r)
        return ctx.makeImage()
    }

    /// 模糊版：先縮到 1/4（最寬 720 px）再高斯模糊，半徑隨 amount（0～1）從 2 到 14 px（縮小後的像素，約等於原圖 8～56 px）。
    /// 邊緣用 clampedToExtent 防發灰，裁回原大小。顯示時由 UIImageView 等比鋪滿，和背景圖對齊
    static func blurred(_ cg: CGImage, amount: Double) -> CGImage? {
        let k = min(0.25, 720 / CGFloat(max(1, cg.width)))
        let w = max(8, Int(CGFloat(cg.width) * k)), h = max(8, Int(CGFloat(cg.height) * k))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let small = ctx.makeImage() else { return nil }
        let input = CIImage(cgImage: small)
        guard let f = CIFilter(name: "CIGaussianBlur") else { return small }
        f.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        f.setValue(2 + 12 * amount, forKey: kCIInputRadiusKey)
        guard let out = f.outputImage?.cropped(to: input.extent) else { return small }
        return CIContext(options: [.cacheIntermediates: false]).createCGImage(out, from: input.extent) ?? small
    }

    /// 強調色：縮到 24×24，取飽和度 × 亮度最高的一成像素的平均色；圖裏沒什麼顏色（灰白照片）就用系統藍。
    /// 再把亮度壓到 0.45～0.72、飽和度至少 0.45，保證白字看得清
    static func accentColor(_ cg: CGImage) -> UIColor {
        let fallback = UIColor.systemBlue
        let n = 24
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return fallback }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var cand: [(score: CGFloat, c: UIColor)] = []
        for i in 0..<(n * n) {
            let c = UIColor(red: CGFloat(px[i * 4]) / 255, green: CGFloat(px[i * 4 + 1]) / 255, blue: CGFloat(px[i * 4 + 2]) / 255, alpha: 1)
            var hh: CGFloat = 0, ss: CGFloat = 0, bb: CGFloat = 0, aa: CGFloat = 0
            c.getHue(&hh, saturation: &ss, brightness: &bb, alpha: &aa)
            cand.append((ss * bb, c))
        }
        cand.sort { $0.score > $1.score }
        let top = cand.prefix(max(1, cand.count / 10))
        guard let best = top.first, best.score > 0.12 else { return fallback }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        for t in top { var x: CGFloat = 0, y: CGFloat = 0, z: CGFloat = 0, w: CGFloat = 0; t.c.getRed(&x, green: &y, blue: &z, alpha: &w); r += x; g += y; b += z }
        let m = CGFloat(top.count)
        var hh: CGFloat = 0, ss: CGFloat = 0, bb: CGFloat = 0, aa: CGFloat = 0
        UIColor(red: r / m, green: g / m, blue: b / m, alpha: 1).getHue(&hh, saturation: &ss, brightness: &bb, alpha: &aa)
        return UIColor(hue: hh, saturation: max(0.45, ss), brightness: min(0.72, max(0.45, bb)), alpha: 1)
    }

    private func manifest(_ id: String) -> SkinManifest? {
        if let m = manifests[id] { return m }
        guard let p = Bundle.main.path(forResource: "skin_" + id, ofType: "json"),
              let d = FileManager.default.contents(atPath: p), let m = SkinManifest.parse(d), m.id == id else { return nil }
        manifests[id] = m
        return m
    }

    private func image(_ file: String) -> UIImage? {
        if let i = images[file] { return i }
        let name = (file as NSString).deletingPathExtension
        guard let p = Bundle.main.path(forResource: name, ofType: "png"), let d = FileManager.default.contents(atPath: p),
              let i = UIImage(data: d, scale: 3) else { return nil }        // 畫師按 @3x 出圖
        images[file] = i
        return i
    }

    /// 收起鍵盤釋放界面時調：放掉讀過的圖和清單（視圖上還用着的圖由視圖自己持有，視圖放掉時一起釋放）
    func release() {
        images.removeAll(); looks.removeAll(); manifests.removeAll()
    }
}
