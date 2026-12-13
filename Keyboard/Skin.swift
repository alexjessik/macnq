import UIKit
import ImageIO
import CoreImage

/// 1.0.1 皮肤框架（交接说明 三 E）：把 skin_<id>.json 描述的图贴到键盘上。格式见 Keyboard/SkinManifest.swift。
/// - 默认「无」（NqPrefs.skinPack == ""）：look(dark:) 返回 nil，键盘的每一处都走原来的代码，界面完全不变。
/// - 内置皮肤在键盘扩展资源里（Bundle.main = 扩展），不需要完全访问。
/// - 图片用 UIImage(contentsOfFile:) 读（不进系统的 imageNamed 缓存），读过的放 SkinStore 的缓存；
///   键盘收起释放界面时（UIRelease：KeyboardViewController.releaseUI）调 release() 一起放掉，下次出现再读。
/// - 候选栏左上「青」字标志不随皮肤变（候选栏仍按原来的主题上色，皮肤只在它下面垫一张背景图）。
/// - 图按 @3x 读；键面九宫格拉伸（四角 10pt），空格左右 32pt 可拉、中间画不拉；九宫格布局每键一张图只是预留（SkinVariant.t9Keys，现在不显示）。
/// build-59 字母键每键一张图（木棉起）：图已按屏幕倍率解码好；corner = 花所在的角（键比例和图不同时以这个角为锚点裁切）
final class SkinLetterArt {
    let image: UIImage
    let top: Bool, right: Bool
    /// build-60（用户 2026-11-22）：九宫格 2～9 用的「只有花」的透明图：叠在 letterTile 键面上，按键高缩放、贴花所在的角（不铺满）
    /// build-60 四改：全键盘每键图也在读入时抠成「只有花」的透明图（overlay），和九宫格一样叠在 letterTile 上
    let overlay: Bool
    /// build-60 四改：花（不透明部分）在图里的范围（0～1，左上为 0），用来和字母保持距离
    let box: CGRect
    /// build-60 六改（用户 2026-11-22 15:56）：overlay 图高 = 键高 × scale；九宫格角花 1.5（花约占键高 39%），全键盘 1
    let scale: CGFloat
    init(image: UIImage, top: Bool, right: Bool, overlay: Bool = false, box: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), scale: CGFloat = 1) {
        self.image = image; self.top = top; self.right = right; self.overlay = overlay; self.box = box; self.scale = scale
    }

    /// overlay：按键高等比缩放（图高 = 键高 × f），贴花所在的角；否则等比铺满（aspect fill），锚在花所在的角
    func frame(in b: CGRect, factor f: CGFloat = 1) -> CGRect {
        let iw = image.size.width, ih = image.size.height
        guard iw > 0, ih > 0, b.width > 0, b.height > 0 else { return b }
        let k = (overlay ? b.height / ih * scale : max(b.width / iw, b.height / ih)) * f
        let w = iw * k, h = ih * k
        return CGRect(x: right ? b.maxX - w : b.minX, y: top ? b.minY : b.maxY - h, width: w, height: h)
    }

    /// build-60 四改（用户 2026-11-22）：花按键高等比缩放、贴住原来的角；花和字母的字形框至少留 gap（4pt），
    /// 放不下就再缩小（每次 ×0.92，最小到原来的 0.35）。letter = 字母字形在键里的范围（nil = 不避让）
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

/// 2026-12-07 整图皮肤（PhotoSkin）：一张图铺满键盘，键面半透明 + 磨砂（键下面垫同一张图的模糊版，按键形状裁出来，
/// 见 KeyboardViewController.updatePhotoFrost）。颜色都由深浅模式定：浅 = 白色半透明键面、黑字；深 = 深灰半透明键面、白字（图同时压暗）
final class PhotoLook {
    let background: UIImage          // 整张图（深色已压暗），按键盘大小等比铺满、居中裁切
    let frost: UIImage?              // 模糊版（同比例、小尺寸），模糊为 0 时 nil
    let accent: UIColor              // 回车键（从图里取的最鲜明的颜色，调到白字看得清）
    init(background: UIImage, frost: UIImage?, accent: UIColor) { self.background = background; self.frost = frost; self.accent = accent }
}

struct SkinLook {
    let id: String
    var photo: PhotoLook?            // 2026-12-07：整图皮肤；nil = 普通皮肤
    var letterKeys: [Character: SkinLetterArt] = [:]   // build-59：每键图（小写字母 → 图）；空 = 全用 letterTile（竹熊等）
    var t9Flowers: [Int: SkinLetterArt] = [:]          // build-60：九宫格 2～9 的角花（skin_<id>_t9_<d>_<light|dark>.png，透明底）；空 = 不加
    var keyboardBg: UIImage?
    var candBarBg: UIImage?
    var spaceKey: UIImage?
    var returnKey: UIImage?
    var letterTile: UIImage?
    var funcTile: UIImage?
    var pressedKey: UIImage?
    var spaceFill: UIColor?       // 空格底色 = 空格图左边缘中点的颜色（画师：左右两边是纯色），先铺满整个键
    var spaceArt: ClosedRange<CGFloat> = 0...1   // 空格图里画的横向范围（两边和 spaceFill 一样的纯色列不算）
    var letterColor: UIColor?     // 字母键键面中心的颜色：主题里用到「键色」的地方（放大预览、长按条等）跟皮肤走
    var funcColor: UIColor?       // 功能键键面中心的颜色：九宫格左栏等用「功能键色」的地方跟皮肤走
    var pressed: UIColor?
    var keyText: UIColor?
    var keyboardColor: UIColor?   // build-60：键盘底纯色（没有 keyboardBg 图时用）
    var spaceHideName = false     // build-60 二改：空格画出来时藏输入法名字（木棉）；竹熊照常显示

    /// 按键区用的配色：按下高亮色、按键文字色换成皮肤的；键面图由 KeyboardView 贴（skinLetter / skinFunc / skinPressed）；缺的部件保持原主题。
    /// 底色（background）、候选栏（bar）、强调色等不动——候选栏、面板、「青」标志都照原来的主题。
    func keyTheme(_ base: Theme) -> Theme {
        var t = base
        if let c = letterColor { t.key = c }
        if let c = funcColor { t.special = c }
        if let c = pressed { t.keyPressed = c }
        if let c = keyText { t.keyText = c }
        if let p = photo {
            t.shadow = .clear                       // 半透明键面不画阴影（阴影会从键面透出来，显脏）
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

    /// 现在选的皮肤，nil = 无（默认）。scale = 屏幕倍率（每键图按它解码）
    func look(dark: Bool, scale: CGFloat = 3) -> SkinLook? {
        let id = SkinCatalog.normalized(NqPrefs.skinPack)
        if id != currentId { release(); currentId = id }     // build-59：换皮肤（含换成「无」）时放掉上一套的图
        guard !id.isEmpty else { return nil }
        if PhotoSkin.isPhoto(id) {
            let key = id + (dark ? "|d" : "|l") + "|\(PhotoSkin.stamp)|\(PhotoSkin.keyAlpha)|\(PhotoSkin.blur)|\(PhotoSkin.formSuffix ?? "")"   // 折叠屏开合换图
            if let l = looks[key] { return l }
            looks = looks.filter { !$0.key.hasPrefix(id + "|") }       // 只留一套（整图大，深浅切换时放掉另一套）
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
            case .spaceKey: return i          // 不拉：按比例放在键中间，两边用图左边缘的纯色补（spaceFill）
            default:
                let s = min(10, i.size.width / 2 - 1, i.size.height / 2 - 1)
                return i.resizableImage(withCapInsets: UIEdgeInsets(top: s, left: s, bottom: s, right: s), resizingMode: .stretch)
            }
        }
        func color(_ c: SkinRGBA?) -> UIColor? { c.map { UIColor(red: $0.r, green: $0.g, blue: $0.b, alpha: $0.a) } }
        // build-74（用户 2026-11-30）：空格不再自成一色——抠掉空格图的底色（以左边缘中点为准）只留画，叠在功能键（中/英）键面上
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

    /// build-59：每键图。按屏幕倍率解码一次（ImageIO 缩到 126 px × scale / 3 高，解码后缓存），不进 images 缓存
    /// build-60（用户 2026-11-22 14:18）：九宫格 2～9 键的角花。木棉的图是从 a d g j m p t w 的每键图里抠出来的花（透明底），
    /// 叠在九宫格键面（letterTile）上；按屏幕倍率解码，同 letterArts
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

    /// build-60 四改：每键图 → 只有花的透明图。和键面中心颜色差 ≤18 的像素全透明、≥48 全不透明、中间渐变；
    /// 四边各 4 px（@3x）的一圈（键面圆角、阴影）全透明
    /// refX：底色取样点的横向位置（0～1，竖向取中点）；默认 0.5 = 键中心（每键图），空格图用 0.01（画在中间、两边是纯底色）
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
                // 预乘颜色还原后比较
                let r = Int(px[o]) * 255 / a, g = Int(px[o + 1]) * 255 / a, b = Int(px[o + 2]) * 255 / a
                let d = abs(r - ref.0) + abs(g - ref.1) + abs(b - ref.2)
                k = min(1, max(0, Double(d - 18) / 30))
            }
            if k < 1 { for i in 0..<4 { px[o + i] = UInt8(Double(px[o + i]) * k) } }
        } }
        return ctx.makeImage()
    }

    /// 透明底图里不透明部分（alpha > 128）的范围（0～1，左上为 0）；没有 = 整张
    static func alphaBox(_ cg: CGImage) -> CGRect {
        let w = cg.width, h = cg.height
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        guard w > 1, h > 1 else { return whole }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return whole }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))      // 内存里第 0 行 = 图的最上一行
        var x0 = w, y0 = h, x1 = -1, y1 = -1
        for y in 0..<h { for x in 0..<w where px[(y * w + x) * 4 + 3] > 128 {
            x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
        } }
        guard x1 >= x0, y1 >= y0 else { return whole }
        return CGRect(x: CGFloat(x0) / CGFloat(w), y: CGFloat(y0) / CGFloat(h),
                      width: CGFloat(x1 - x0 + 1) / CGFloat(w), height: CGFloat(y1 - y0 + 1) / CGFloat(h))
    }

    /// 透明底的花图：花（不透明像素）多在哪个角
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
            // build-60 四改：抠掉键面底色和四边，只留花（透明底），叠在 letterTile 上按键高缩放——iPad 键宽矮时花不再被放大压到字母
            guard let fl = Self.knockOut(cg) else { continue }
            out[c] = SkinLetterArt(image: UIImage(cgImage: fl, scale: s, orientation: .up), top: corner.top, right: corner.right, overlay: true,
                                   box: Self.alphaBox(fl))
        }
        return out
    }

    /// 花在哪个角：四个角各取 1/3 × 1/3 的块，和键面中心颜色差得最多的那个（画师：右上或右下）
    static func flowerCorner(_ cg: CGImage) -> (top: Bool, right: Bool) {
        let w = cg.width, h = cg.height
        guard w > 3, h > 3 else { return (true, true) }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (true, true) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))      // 内存里第 0 行 = 图的最上一行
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


    /// 图里「画」的横向范围：从两边往里找第一列和左边缘中点颜色差得多的像素（透明不算）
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
                // build-60：圆角抗锯齿的半透明像素（预乘后颜色变暗）不算画——竹熊空格图四角 alpha 81～128 曾被当成画，
                // 画的范围成了整张图宽，iPhone 竖屏空格放不下就把熊猫藏了（build 58/59 回归）
                if px[o + 3] < 250 { continue }
                if abs(Int(px[o]) - ref.0) + abs(Int(px[o + 1]) - ref.1) + abs(Int(px[o + 2]) - ref.2) > 24 { return true }
            }
            return false
        }
        guard let lo = (0..<w).first(where: differs), let hi = (0..<w).reversed().first(where: differs) else { return nil }
        return CGFloat(lo) / CGFloat(w)...CGFloat(hi + 1) / CGFloat(w)
    }

    /// 图上 (fx, fy)（0～1，左上为 0）处的颜色（读一个像素）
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

    // MARK: 整图皮肤
    /// 读图（最长边 = 屏幕最长边像素，最多 2900）→ 深色压暗 → 模糊版（1/4 尺寸）→ 强调色。键面颜色按深浅模式和不透明度设置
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

    /// 盖一层黑（深色模式用）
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

    /// 模糊版：先缩到 1/4（最宽 720 px）再高斯模糊，半径随 amount（0～1）从 2 到 14 px（缩小后的像素，约等于原图 8～56 px）。
    /// 边缘用 clampedToExtent 防发灰，裁回原大小。显示时由 UIImageView 等比铺满，和背景图对齐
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

    /// 强调色：缩到 24×24，取饱和度 × 亮度最高的一成像素的平均色；图里没什么颜色（灰白照片）就用系统蓝。
    /// 再把亮度压到 0.45～0.72、饱和度至少 0.45，保证白字看得清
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
              let i = UIImage(data: d, scale: 3) else { return nil }        // 画师按 @3x 出图
        images[file] = i
        return i
    }

    /// 收起键盘释放界面时调：放掉读过的图和清单（视图上还用着的图由视图自己持有，视图放掉时一起释放）
    func release() {
        images.removeAll(); looks.removeAll(); manifests.removeAll()
    }
}
