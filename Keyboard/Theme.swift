import UIKit

/// 键盘配色。可爱粉色、海洋蓝的颜色和 Windows 版 src/ui.c 的配色表一样。
/// 想改颜色：改下面 rgb(红, 绿, 蓝) 的三个数，0-255。
struct Theme {
    var background: UIColor      // 键盘底色
    var key: UIColor             // 字母键
    var keyPressed: UIColor      // 按下时
    var special: UIColor         // 功能键（删除、123、回车…）
    var keyText: UIColor         // 键上的字
    var shadow: UIColor          // 键的阴影
    var bar: UIColor             // 候选栏底色
    var candText: UIColor        // 候选字
    var candFirst: UIColor       // 第一个候选
    var hint: UIColor            // 编码提示
    var accent: UIColor          // 回车键、开关颜色
    var accentText: UIColor
    var deco: UIColor            // 小图标（爱心 / 海豚）
    var decoKind: Int            // 0 无  1 爱心  2 海豚
    // 2026-12-13 彩色主题「彩虹」「极光幻彩」（ColorThemes.swift，三款共用）新增。下面都有默认值：
    // 经典、可爱粉色、海洋蓝、自定义不设 = nil / 0 = 原来的样子，一点不变
    var letterColors: [UIColor]? = nil     // 字母按列上色（第 1～10 列）；九宫格 2～9 键按 t9KeyColumnMap 取列
    var number: UIColor? = nil             // 字母键右上角小数字（nil = 原来按键上字色推出）
    var returnKey: UIColor? = nil          // 回车键底色：有值 = 回车一直是这个色（主题紫），不看 accentReturn
    var returnText: UIColor? = nil         // 回车键图标 / 字
    var codeText: UIColor? = nil           // 候选栏上的编码（nil = candFirst）
    var candHighlight: UIColor? = nil      // 第一个候选的底色（nil = 不画）
    var popup: UIColor? = nil              // 长按弹出层底色（nil = key）
    var selected: UIColor? = nil           // 弹出层选中格底色（nil = accent）
    var selectedText: UIColor? = nil       // 弹出层选中格的字（nil = accentText）
    var fullLabel: UIColor? = nil          // 弹出层「全」角标（nil = 按文字色，见 PopupBadge）
    var halfLabel: UIColor? = nil          // 弹出层「半」角标
    var glow: UIColor? = nil               // 字母发光色（表里只有 极光幻彩 深色有）；nil = 不发光
    var glowRadius: CGFloat = 0            // 发光半径（pt）
    var variantDark: Bool? = nil           // 彩色主题用的是深色版还是浅色版（跟随系统深浅色时比对）；其它主题 nil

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
        case ColorThemes.rainbowStyle, ColorThemes.auroraStyle:      // 2026-12-13 彩虹 4 / 极光幻彩 5：跟随系统深浅色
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

    /// 可爱粉色（ui.c 第 1 组）
    static let pink = Theme(
        background: rgb(255, 222, 234), key: rgb(255, 244, 248), keyPressed: rgb(255, 205, 225),
        special: rgb(250, 196, 218), keyText: rgb(110, 62, 88), shadow: rgb(244, 143, 177),
        bar: rgb(255, 222, 234), candText: rgb(110, 62, 88), candFirst: rgb(236, 72, 140),
        hint: rgb(214, 132, 168), accent: rgb(236, 72, 140), accentText: .white,
        deco: rgb(255, 105, 160), decoKind: 0)     // build-8：不再画爱心（占候选位置）

    /// 海洋蓝（ui.c 第 2 组）
    static let ocean = Theme(
        background: rgb(214, 238, 252), key: rgb(240, 250, 255), keyPressed: rgb(200, 232, 250),
        special: rgb(176, 214, 240), keyText: rgb(18, 62, 104), shadow: rgb(64, 150, 214),
        bar: rgb(214, 238, 252), candText: rgb(18, 62, 104), candFirst: rgb(0, 112, 192),
        hint: rgb(92, 150, 196), accent: rgb(0, 112, 192), accentText: .white,
        deco: rgb(30, 120, 200), decoKind: 0)      // build-8：不再画海豚（占候选位置）

    // MARK: 彩色主题（2026-12-13）
    private static func hex(_ v: UInt32) -> UIColor { rgb(Int((v >> 16) & 0xFF), Int((v >> 8) & 0xFF), Int(v & 0xFF)) }

    /// 彩虹 / 极光幻彩：色值全在 ColorThemes.swift（= 设计稿 JSON，单元测试 tools/test/colorthemes 核对）。
    /// 字母键的字按列上色；数字、功能键、候选栏用表里的中性色；只有回车用主题紫（returnKeyBackground / returnIconColor）。
    /// 原来用 accent 的地方（shift 锁定、中英键 / 简繁的当前项、设置开关）用中性的功能键图标色，不用紫色。
    /// 阴影色表里没有：浅色 = 功能键色压暗 30%，深色 = 键盘底色压暗 50%（和经典一样只是键底 1pt 细线）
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
        t.selectedText = best(on: sel, [ret, fn])          // 深色版选中格是紫底白字，浅色版是浅紫底深字
        t.fullLabel = hex(v.fullWidthLabelColor)
        t.halfLabel = hex(v.halfWidthLabelColor)
        if v.hasGlow {
            let a = CGFloat(v.glowColor & 0xFF) / 255
            t.glow = hex(v.glowColor >> 8).withAlphaComponent(a)
            t.glowRadius = CGFloat(v.glowRadiusPx)          // 设计稿 px 按 pt 用（CSS px = iOS pt）
        }
        t.variantDark = dark
        return t
    }

    /// 键上主字的颜色：字母键（26 键按 QWERTY 列、九宫格 2～9 键按 t9KeyColumnMap）用列色；其余（数字、符号、功能键）nil = keyText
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

    // MARK: 自定义颜色（build-8）
    /// 自定义配色的预设色块（色相, 饱和度, 亮度）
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
    /// WCAG 相对亮度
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
    /// 在一组颜色里挑和 bg 对比度最高的
    private static func best(on bg: UIColor, _ list: [UIColor]) -> UIColor {
        list.max { contrast($0, bg) < contrast($1, bg) } ?? .black
    }
    /// 同色相里找一个和 bg 对比度够（≥ need）的强调色：浅底往深找，深底往亮找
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

    /// 由一个颜色推出整套配色：底色 = 选的颜色，按键 / 文字 / 强调色自动保证对比度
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

/// 候选栏左边的小图标：爱心 / 海豚（形状和 Windows 版一样）
final class DecoView: UIView {
    var kind = 0 { didSet { setNeedsDisplay() } }
    var color: UIColor = .clear { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) { super.init(frame: frame); isOpaque = false; isUserInteractionEnabled = false }
    required init?(coder: NSCoder) { fatalError() }

    /// 海豚轮廓：160 × 110 的格子里的点，鼻尖朝右（同 ui.c 的 dolphin()）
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
