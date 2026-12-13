import UIKit

/// 鍵盤配色。可愛粉色、海洋藍的顏色和 Windows 版 src/ui.c 的配色表一樣。
/// 想改顏色：改下面 rgb(紅, 綠, 藍) 的三個數，0-255。
struct Theme {
    var background: UIColor      // 鍵盤底色
    var key: UIColor             // 字母鍵
    var keyPressed: UIColor      // 按下時
    var special: UIColor         // 功能鍵（刪除、123、回車…）
    var keyText: UIColor         // 鍵上的字
    var shadow: UIColor          // 鍵的陰影
    var bar: UIColor             // 候選欄底色
    var candText: UIColor        // 候選字
    var candFirst: UIColor       // 第一個候選
    var hint: UIColor            // 編碼提示
    var accent: UIColor          // 回車鍵、開關顏色
    var accentText: UIColor
    var deco: UIColor            // 小圖標（愛心 / 海豚）
    var decoKind: Int            // 0 無  1 愛心  2 海豚
    // 2026-12-13 彩色主題「彩虹」「極光幻彩」（ColorThemes.swift，三款共用）新增。下面都有預設值：
    // 經典、可愛粉色、海洋藍、自定義不設 = nil / 0 = 原來的樣子，一點不變
    var letterColors: [UIColor]? = nil     // 字母按列上色（第 1～10 列）；九宮格 2～9 鍵按 t9KeyColumnMap 取列
    var number: UIColor? = nil             // 字母鍵右上角小數字（nil = 原來按鍵上字色推出）
    var returnKey: UIColor? = nil          // 回車鍵底色：有值 = 回車一直是這個色（主題紫），不看 accentReturn
    var returnText: UIColor? = nil         // 回車鍵圖標 / 字
    var codeText: UIColor? = nil           // 候選欄上的編碼（nil = candFirst）
    var candHighlight: UIColor? = nil      // 第一個候選的底色（nil = 不畫）
    var popup: UIColor? = nil              // 長按彈出層底色（nil = key）
    var selected: UIColor? = nil           // 彈出層選中格底色（nil = accent）
    var selectedText: UIColor? = nil       // 彈出層選中格的字（nil = accentText）
    var fullLabel: UIColor? = nil          // 彈出層「全」角標（nil = 按文字色，見 PopupBadge）
    var halfLabel: UIColor? = nil          // 彈出層「半」角標
    var glow: UIColor? = nil               // 字母發光色（表裏只有 極光幻彩 深色有）；nil = 不發光
    var glowRadius: CGFloat = 0            // 發光半徑（pt）
    var variantDark: Bool? = nil           // 彩色主題用的是深色版還是淺色版（跟隨系統深淺色時比對）；其它主題 nil

    /// build-75：iOS 27 系统键盘宿主底板色（模拟器取色；真机截图 224,225,234 / 底部 225,227,231，差 1～2 看不出）
    static func hostPlate(dark: Bool) -> UIColor { dark ? rgb(32, 32, 32) : rgb(224, 225, 232) }

    private static func rgb(_ r: Int, _ g: Int, _ b: Int) -> UIColor {
        UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }

    static func current(dark: Bool) -> Theme {
        switch Settings.shared.skin {
        case 1: return pink
        case 2: return ocean
        case 3:
            let c = Settings.shared.customColor
            return custom(h: c.h, s: c.s, b: c.b)
        case ColorThemes.rainbowStyle, ColorThemes.auroraStyle:      // 2026-12-13 彩虹 4 / 極光幻彩 5：跟隨系統深淺色
            if let v = ColorThemes.variant(style: Settings.shared.skin, dark: dark) { return color(v, dark: dark) }
            return dark ? classicDark : classic
        default: return dark ? classicDark : classic
        }
    }

    /// 经典：和系统键盘差不多
    /// build-75（用户 2026-12-01）：底色改成 iOS 27 系统键盘底板色（浅 224,225,232；深 32,32,32），
    /// 系统在候选栏上方多留的约 17pt 浅色带、底部地球键那块都是这个色，底色一致就看不出分界（只视觉弱化，不检测）
    static let classic = Theme(
        background: rgb(224, 225, 232), key: .white, keyPressed: rgb(188, 192, 199),
        special: rgb(172, 177, 187), keyText: .black, shadow: rgb(137, 139, 143),
        bar: rgb(224, 225, 232), candText: .black, candFirst: rgb(0, 102, 220),
        hint: rgb(120, 124, 132), accent: rgb(0, 122, 255), accentText: .white,
        deco: .clear, decoKind: 0)

    static let classicDark = Theme(
        background: rgb(32, 32, 32), key: rgb(107, 107, 107), keyPressed: rgb(70, 70, 70),
        special: rgb(70, 70, 70), keyText: .white, shadow: rgb(20, 20, 20),
        bar: rgb(32, 32, 32), candText: .white, candFirst: rgb(100, 170, 255),
        hint: rgb(160, 160, 165), accent: rgb(10, 132, 255), accentText: .white,
        deco: .clear, decoKind: 0)

    /// 可愛粉色（ui.c 第 1 組）
    static let pink = Theme(
        background: rgb(255, 222, 234), key: rgb(255, 244, 248), keyPressed: rgb(255, 205, 225),
        special: rgb(250, 196, 218), keyText: rgb(110, 62, 88), shadow: rgb(244, 143, 177),
        bar: rgb(255, 222, 234), candText: rgb(110, 62, 88), candFirst: rgb(236, 72, 140),
        hint: rgb(214, 132, 168), accent: rgb(236, 72, 140), accentText: .white,
        deco: rgb(255, 105, 160), decoKind: 0)     // build-8：不再畫愛心（占候選位置）

    /// 海洋藍（ui.c 第 2 組）
    static let ocean = Theme(
        background: rgb(214, 238, 252), key: rgb(240, 250, 255), keyPressed: rgb(200, 232, 250),
        special: rgb(176, 214, 240), keyText: rgb(18, 62, 104), shadow: rgb(64, 150, 214),
        bar: rgb(214, 238, 252), candText: rgb(18, 62, 104), candFirst: rgb(0, 112, 192),
        hint: rgb(92, 150, 196), accent: rgb(0, 112, 192), accentText: .white,
        deco: rgb(30, 120, 200), decoKind: 0)      // build-8：不再畫海豚（占候選位置）

    // MARK: 彩色主題（2026-12-13）
    private static func hex(_ v: UInt32) -> UIColor { rgb(Int((v >> 16) & 0xFF), Int((v >> 8) & 0xFF), Int(v & 0xFF)) }

    /// 彩虹 / 極光幻彩：色值全在 ColorThemes.swift（= 設計稿 JSON，單元測試 tools/test/colorthemes 覈對）。
    /// 字母鍵的字按列上色；數字、功能鍵、候選欄用表裏的中性色；只有回車用主題紫（returnKeyBackground / returnIconColor）。
    /// 原來用 accent 的地方（shift 鎖定、中英鍵 / 簡繁的當前項、設定開關）用中性的功能鍵圖標色，不用紫色。
    /// 陰影色表裏沒有：淺色 = 功能鍵色壓暗 30%，深色 = 鍵盤底色壓暗 50%（和經典一樣只是鍵底 1pt 細線）
    static func color(_ v: ColorThemeVariant, dark: Bool) -> Theme {
        let fn = hex(v.functionIconColor), key = hex(v.letterKeyBackground)
        let sel = hex(v.selectedColor), ret = hex(v.returnIconColor)
        var t = Theme(
            background: hex(v.keyboardBackground), key: key, keyPressed: hex(v.pressedStateBackground),
            special: hex(v.functionKeyBackground), keyText: fn,
            shadow: dark ? mix(hex(v.keyboardBackground), .black, 0.5) : mix(hex(v.functionKeyBackground), .black, 0.3),
            bar: hex(v.candidateBarBackground), candText: hex(v.candidateTextColor), candFirst: hex(v.candidateTextColor),
            hint: hex(v.codeTextColor), accent: fn, accentText: key, deco: .clear, decoKind: 0)
        t.letterColors = v.columnLetterColors.map(hex)
        t.number = hex(v.numberColor)
        t.returnKey = hex(v.returnKeyBackground)
        t.returnText = ret
        t.codeText = hex(v.codeTextColor)
        t.candHighlight = hex(v.candidateSelectedHighlight)
        t.popup = hex(v.popupBackground)
        t.selected = sel
        t.selectedText = best(on: sel, [ret, fn])          // 深色版選中格是紫底白字，淺色版是淺紫底深字
        t.fullLabel = hex(v.fullWidthLabelColor)
        t.halfLabel = hex(v.halfWidthLabelColor)
        if v.hasGlow {
            let a = CGFloat(v.glowColor & 0xFF) / 255
            t.glow = hex(v.glowColor >> 8).withAlphaComponent(a)
            t.glowRadius = CGFloat(v.glowRadiusPx)          // 設計稿 px 按 pt 用（CSS px = iOS pt）
        }
        t.variantDark = dark
        return t
    }

    /// 鍵上主字的顏色：字母鍵（26 鍵按 QWERTY 列、九宮格 2～9 鍵按 t9KeyColumnMap）用列色；其餘（數字、符號、功能鍵）nil = keyText
    func letterColor(_ kind: Key.Kind) -> UIColor? {
        guard let cols = letterColors, cols.count == 10 else { return nil }
        switch kind {
        case .char(let s) where s.count == 1:
            guard let ch = s.first, ch.isASCII, ch.isLetter, let i = ColorThemes.letterColumn(ch) else { return nil }
            return cols[i]
        case .t9(let d):
            return ColorThemes.t9Column(digit: d).map { cols[$0] }
        default: return nil
        }
    }

    // MARK: 自定義顏色（build-8）
    /// 自定義配色的預設色塊（色相, 飽和度, 亮度）
    static let swatches: [(CGFloat, CGFloat, CGFloat)] = [
        (0.00, 0.55, 0.95), (0.03, 0.70, 0.90), (0.08, 0.60, 0.98), (0.13, 0.55, 0.98),
        (0.17, 0.45, 0.95), (0.25, 0.45, 0.85), (0.33, 0.45, 0.75), (0.42, 0.50, 0.75),
        (0.48, 0.45, 0.85), (0.53, 0.45, 0.90), (0.58, 0.55, 0.90), (0.62, 0.60, 0.85),
        (0.68, 0.45, 0.90), (0.75, 0.40, 0.90), (0.83, 0.40, 0.95), (0.92, 0.35, 0.98),
        (0.95, 0.12, 0.98), (0.10, 0.12, 0.96), (0.55, 0.10, 0.95), (0.00, 0.00, 0.88),
        (0.60, 0.50, 0.35), (0.40, 0.50, 0.30), (0.75, 0.45, 0.30), (0.00, 0.00, 0.18),
    ]

    private static func comps(_ c: UIColor) -> (CGFloat, CGFloat, CGFloat) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b)
    }
    /// WCAG 相對亮度
    static func luminance(_ c: UIColor) -> CGFloat {
        func ch(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let (r, g, b) = comps(c)
        return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b)
    }
    static func contrast(_ a: UIColor, _ b: UIColor) -> CGFloat {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
    static func mix(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        let (r1, g1, b1) = comps(a), (r2, g2, b2) = comps(b)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }
    private static func hsb(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat) -> UIColor {
        UIColor(hue: h, saturation: max(0, min(1, s)), brightness: max(0, min(1, b)), alpha: 1)
    }
    /// 在一組顏色裏挑和 bg 對比度最高的
    private static func best(on bg: UIColor, _ list: [UIColor]) -> UIColor {
        list.max { contrast($0, bg) < contrast($1, bg) } ?? .black
    }
    /// 同色相里找一個和 bg 對比度夠（≥ need）的強調色：淺底往深找，深底往亮找
    private static func accentFor(h: CGFloat, s: CGFloat, on bg: UIColor, need: CGFloat) -> UIColor {
        let sat = s < 0.08 ? 0 : max(0.55, s)
        let light = luminance(bg) > 0.3
        var steps: [CGFloat] = []
        for i in 0...16 { steps.append(light ? 0.85 - CGFloat(i) * 0.05 : 0.55 + CGFloat(i) * 0.03) }
        for v in steps {
            let c = hsb(h, light ? sat : sat * 0.7, v)
            if contrast(c, bg) >= need { return c }
        }
        return light ? hsb(h, sat, 0.25) : hsb(h, sat * 0.4, 1)
    }

    /// 由一個顏色推出整套配色：底色 = 選的顏色，按鍵 / 文字 / 強調色自動保證對比度
    static func custom(h: CGFloat, s: CGFloat, b: CGFloat) -> Theme {
        let bg = hsb(h, s, b)
        let light = luminance(bg) > 0.3
        let darkText = hsb(h, min(s, 0.5), 0.16)
        let key: UIColor, keyPressed: UIColor, special: UIColor, shadow: UIColor
        if light {
            key = mix(bg, .white, 0.78)
            keyPressed = mix(bg, .white, 0.30)
            special = mix(bg, .black, 0.12)
            shadow = mix(bg, .black, 0.35)
        } else {
            key = mix(bg, .white, 0.24)
            keyPressed = mix(bg, .white, 0.10)
            special = mix(bg, .white, 0.12)
            shadow = mix(bg, .black, 0.55)
        }
        let keyText = best(on: key, [darkText, .white])
        let candText = best(on: bg, [darkText, .white])
        let candFirst = accentFor(h: h, s: s, on: bg, need: 3.0)
        let accent = accentFor(h: h, s: s, on: key, need: 2.2)
        let accentText = best(on: accent, [.white, darkText])
        let hint = mix(candText, bg, 0.4)
        return Theme(background: bg, key: key, keyPressed: keyPressed, special: special, keyText: keyText,
                     shadow: shadow, bar: bg, candText: candText, candFirst: candFirst, hint: hint,
                     accent: accent, accentText: accentText, deco: .clear, decoKind: 0)
    }
}

/// 候選欄左邊的小圖標：愛心 / 海豚（形狀和 Windows 版一樣）
final class DecoView: UIView {
    var kind = 0 { didSet { setNeedsDisplay() } }
    var color: UIColor = .clear { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) { super.init(frame: frame); isOpaque = false; isUserInteractionEnabled = false }
    required init?(coder: NSCoder) { fatalError() }

    /// 海豚輪廓：160 × 110 的格子裏的點，鼻尖朝右（同 ui.c 的 dolphin()）
    private static let dolphin: [(CGFloat, CGFloat)] = [
        (160,66),(148,60),(138,52),(132,42),(120,36),(100,34),(92,24),(84,14),(72,6),(77,20),
        (76,37),(55,44),(36,53),(24,58),(14,44),(2,38),(10,58),(2,78),(16,70),(26,66),
        (42,72),(62,79),(74,82),(68,98),(88,84),(110,82),(132,76),(146,72),(156,70)]

    override func draw(_ rect: CGRect) {
        guard kind != 0 else { return }
        color.setFill()
        let b = bounds
        if kind == 1 {
            let s = min(b.width, b.height) * 0.8, cx = b.midX, cy = b.midY
            let p = UIBezierPath()
            p.move(to: CGPoint(x: cx, y: cy + s * 0.42))
            p.addCurve(to: CGPoint(x: cx - s * 0.5, y: cy - s * 0.12),
                       controlPoint1: CGPoint(x: cx - s * 0.2, y: cy + s * 0.22),
                       controlPoint2: CGPoint(x: cx - s * 0.5, y: cy + s * 0.08))
            p.addArc(withCenter: CGPoint(x: cx - s * 0.25, y: cy - s * 0.15), radius: s * 0.25,
                     startAngle: .pi, endAngle: 0, clockwise: true)
            p.addArc(withCenter: CGPoint(x: cx + s * 0.25, y: cy - s * 0.15), radius: s * 0.25,
                     startAngle: .pi, endAngle: 0, clockwise: true)
            p.addCurve(to: CGPoint(x: cx, y: cy + s * 0.42),
                       controlPoint1: CGPoint(x: cx + s * 0.5, y: cy + s * 0.08),
                       controlPoint2: CGPoint(x: cx + s * 0.2, y: cy + s * 0.22))
            p.close(); p.fill()
        } else {
            let w = min(b.width, b.height * 16 / 11), h = w * 11 / 16
            let x0 = b.midX - w / 2, y0 = b.midY - h / 2
            let p = UIBezierPath()
            for (i, d) in Self.dolphin.enumerated() {
                let pt = CGPoint(x: x0 + d.0 * w / 160, y: y0 + d.1 * h / 110)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.close(); p.fill()
            UIColor.white.setFill()
            let r = max(1, w / 40)
            UIBezierPath(ovalIn: CGRect(x: x0 + 134 * w / 160 - r, y: y0 + 54 * h / 110 - r, width: r * 2, height: r * 2)).fill()
        }
    }
}
