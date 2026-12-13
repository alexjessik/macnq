import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif   // Linux（tests-linux.yml）：CGFloat / CGRect 在 Foundation 里
#if canImport(UIKit)
import UIKit
#endif

/// 2026-12-12（用户）：长按弹出层（AltPopup）里「全 / 半」角标，对齐系统简体拼音键盘。
/// 念青五笔、念青拼音、念青仓颉三个仓库共用这一个文件，内容一致——改一处，三个仓库同步。
///
/// 规则（用户 2026-12-12 定）：只给与当前键盘状态宽度不同的那一格标角标——
///   中文状态：弹出层里的半角（英文）标点那格标「半」；英文状态：弹出层里的全角（中文）标点那格标「全」；
///   与当前状态同宽的那格不标。只在同一个弹出层里同时有这个符号的另一种宽度时才标（只有一种形态的不标）。
///   字母页、符号页、#+= 页、数字页都按它所处的中 / 英状态（调用方传 chinese）。
/// 弹出层的大小、顺序、默认选中项都不动。范围：只 iPhone 竖屏（applies）；iPad、横屏、Duo 内屏不加。
///
/// 位置、字号、字重、透明度来自模拟器截图实测（公开截图仓库 aabDed/test，fullhalf-badge-1212 分支的 popup.py）。
/// iOS 26 起一套（glass），iOS 18 及以下一套（classic），运行时按系统版本选。
/// 颜色跟随主题：用该格文字色（未选中 = 主题 keyText，选中 = accentText 或 keyText，见 Style）乘以系统量出的透明度。
///
/// 纯判断（forms / style / frame）不依赖 UIKit：单元测试 tools/test/popupbadge（Linux 能跑）。
enum PopupBadge {
    enum Form: Equatable { case full, half }

    /// 全角 → 半角（同一个符号的两种宽度）：
    /// 全角 ASCII 标点 U+FF01～U+FF5E 对应 U+0021～U+007E（不含字母、数字）；￥（U+FFE5）↔ ¥（U+00A5）；
    /// 引号（用户定，系统不配）：“ ” ↔ "，‘ ’ ↔ '（另外 ＂ ↔ "、＇ ↔ ' 本来就在 U+FF02 / U+FF07 里）。
    /// 不配对：。和 .（. 的全角是 ．）、、和 \、《》【】—— … 等——这些不标。
    static let fullToHalf: [String: String] = {
        var m: [String: String] = [:]
        for v in 0xFF01...0xFF5E {
            let h = v - 0xFEE0
            guard let fu = Unicode.Scalar(v), let hu = Unicode.Scalar(h) else { continue }
            let hc = Character(hu)
            if hc.isLetter || hc.isNumber { continue }
            m[String(fu)] = String(hu)
        }
        m["￥"] = "¥"
        m["\u{201C}"] = "\""; m["\u{201D}"] = "\""      // “ ” → "
        m["\u{2018}"] = "'"; m["\u{2019}"] = "'"          // ‘ ’ → '
        return m
    }()

    /// 每格的角标：nil = 不标。chinese = 弹出层所在键盘的中 / 英状态；nil = 不标（@键短语等不是符号的弹出层）
    static func forms(_ choices: [String], chinese: Bool?) -> [Form?] {
        guard let zh = chinese else { return choices.map { _ in nil } }
        let set = Set(choices)
        return choices.map { c in
            if zh {
                // 中文状态：半角那格，且同一层里有它的某个全角形态
                return fullToHalf.contains(where: { $0.value == c && set.contains($0.key) }) ? .half : nil
            }
            // 英文状态：全角那格，且同一层里有它的半角形态
            if let h = fullToHalf[c], set.contains(h) { return .full }
            return nil
        }
    }

    static func text(_ f: Form) -> String { f == .full ? "全" : "半" }

    /// 只 iPhone 竖屏（同 NativeGeometry.applies：屏宽 300～500，Duo 内屏等宽屏不走）
    static func applies(isPad: Bool, screenWidth w: CGFloat, screenHeight h: CGFloat) -> Bool {
        !isPad && w < h && w >= 300 && w <= 500
    }

    /// 角标样式。right / top：角标文字墨迹（字形实际笔画）右边、上边距离格子右边、上边的点数；
    /// size：字号（pt，系统字体）；weight：UIFont.Weight 的数值；
    /// alpha：未选中格，角标 = 主题文字色（keyText）× alpha；
    /// 选中格（蓝底）：selectedAccent = true 时用选中文字色（accentText）× selectedAlpha（iOS 18：白字），
    /// false 时仍用主题文字色 × selectedAlpha（iOS 26：浅色模式蓝底上是半透明黑）。
    struct Style: Equatable {
        var right: CGFloat
        var top: CGFloat
        var size: CGFloat
        var weight: CGFloat
        var alpha: CGFloat
        var selectedAlpha: CGFloat
        var selectedAccent: Bool
    }

    /// iOS 26 起（glass）/ iOS 18 及以下（classic），浅色 / 深色（深色 = 主题文字是浅色）；
    /// compact = 小屏（屏宽 ≤ 375pt，如 iPhone SE / 13 mini）：iOS 18 及以下原生角标位置不同（SE 实测），iOS 26 大小屏一样
    static func style(osMajor: Int, dark: Bool, compact: Bool = false) -> Style {
        if osMajor >= 26 {
            return dark ? glassDark : glassLight
        }
        if compact { return dark ? classicDarkCompact : classicLightCompact }
        return dark ? classicDark : classicLight
    }
    // 系统原生实测（模拟器 iOS 18.6 / 26.5，iPhone 16 Pro Max 440×956 @3x、iPhone SE 3 375×667 @2x，浅 / 深色；测量.md）。
    // right / top = 墨迹（「全」「半」字形实际笔画）右 / 上离格子右 / 上的点数；墨迹约 9×9pt（字号 10、常规字重）。
    //   iOS 26：2.67 / 1.67（SE 2.5 / 1.5 = 同值按 2x 取整）；未选中 = 文字色 × 0.454（浅）/ × 0.537（深）；
    //           选中格（蓝底）也跟文字色：浅色 黑 × 0.42，深色 白 × 0.54。
    //   iOS 18：大屏 5.0 / 4.33，SE 4.5 / 4.5；未选中 = 文字色 × 0.40（浅）/ 白不透明（深，= 文字色 × 1）；选中格 = 白（选中文字色）不透明。
    static let classicLight = Style(right: 5, top: 4.33, size: 10, weight: 0, alpha: 0.40, selectedAlpha: 1, selectedAccent: true)
    static let classicDark = Style(right: 5, top: 4.33, size: 10, weight: 0, alpha: 1, selectedAlpha: 1, selectedAccent: true)
    static let classicLightCompact = Style(right: 4.5, top: 4.5, size: 10, weight: 0, alpha: 0.40, selectedAlpha: 1, selectedAccent: true)
    static let classicDarkCompact = Style(right: 4.5, top: 4.5, size: 10, weight: 0, alpha: 1, selectedAlpha: 1, selectedAccent: true)
    static let glassLight = Style(right: 2.67, top: 1.67, size: 10, weight: 0, alpha: 0.454, selectedAlpha: 0.42, selectedAccent: false)
    static let glassDark = Style(right: 2.67, top: 1.67, size: 10, weight: 0, alpha: 0.537, selectedAlpha: 0.54, selectedAccent: false)

    /// 汉字墨迹在系统字体行框里的位置（相对字号）：墨迹上沿离行框顶 inkTop×size，墨迹右沿离字宽右边 inkRight×size。
    /// 苹方「全」「半」，按我们的截图校准（UILabel sizeToFit 的行框，iOS 18.6 / 26.5 模拟器）。
    static let inkTop: CGFloat = 0.155
    static let inkRight: CGFloat = 0.07

    /// 角标标签（sizeToFit 后大小 = labelSize）在格子 cell 里的 frame：按墨迹对齐 right / top。
    /// pixel = 屏幕像素倍数（2 / 3）：原点对齐到屏幕像素格（origin = 弹出层在窗口里的原点），字形不落在半个像素上
    /// （2x 屏笔画才不发虚，位置也稳定）；0 = 不对齐
    static func frame(cell: CGRect, labelSize: CGSize, style s: Style, pixel: CGFloat = 0, origin: CGPoint = .zero) -> CGRect {
        var x = cell.maxX - s.right + inkRight * s.size - labelSize.width
        var y = cell.minY + s.top - inkTop * s.size
        if pixel > 0 {
            x = ((x + origin.x) * pixel).rounded() / pixel - origin.x
            y = ((y + origin.y) * pixel).rounded() / pixel - origin.y
        }
        return CGRect(x: x, y: y, width: labelSize.width, height: labelSize.height)
    }
}

#if canImport(UIKit)
extension PopupBadge {
    /// 系统主版本（运行时）
    static var osMajor: Int { ProcessInfo.processInfo.operatingSystemVersion.majorVersion }

    /// 小屏（SE / mini）：屏宽 ≤ 375pt
    static var compactHere: Bool { min(UIScreen.main.bounds.width, UIScreen.main.bounds.height) <= 375 }

    /// 当前是否该加角标（iPhone 竖屏）
    static var enabledHere: Bool {
        let b = UIScreen.main.bounds
        return applies(isPad: UIDevice.current.userInterfaceIdiom == .pad, screenWidth: b.width, screenHeight: b.height)
    }

    /// 给弹出层每格建角标标签（不该加的格子 = nil；chinese 见 forms）；调用方 addSubview（加在格子标签之后，盖在上面）
    static func makeLabels(for choices: [String], chinese: Bool?) -> [UILabel?] {
        guard enabledHere else { return choices.map { _ in nil } }
        return forms(choices, chinese: chinese).map { f in
            guard let f else { return nil }
            let l = UILabel()
            l.text = text(f)
            l.isUserInteractionEnabled = false
            l.isAccessibilityElement = false
            return l
        }
    }

    /// 主题是不是深色：按主题按键文字色的亮度（浅字 = 深色主题），自定义主题也适用
    static func isDark(keyText: UIColor) -> Bool {
        var white: CGFloat = 0, a: CGFloat = 1
        keyText.getWhite(&white, alpha: &a)
        return white > 0.5
    }

    /// 排角标：cell = 这一格在弹出层里的 frame；keyText / accentText = 主题的按键文字色 / 选中文字色
    static func update(_ badge: UILabel?, cell: CGRect, keyText: UIColor, accentText: UIColor, selected: Bool) {
        guard let b = badge else { return }
        let s = style(osMajor: osMajor, dark: isDark(keyText: keyText), compact: compactHere)
        let base = selected && s.selectedAccent ? accentText : keyText
        var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0, a: CGFloat = 1
        base.getRed(&r, green: &g, blue: &bl, alpha: &a)
        b.font = .systemFont(ofSize: s.size, weight: UIFont.Weight(rawValue: s.weight))
        b.textColor = UIColor(red: r, green: g, blue: bl, alpha: a * (selected ? s.selectedAlpha : s.alpha))
        b.sizeToFit()
        let o = b.superview?.convert(CGPoint.zero, to: nil) ?? .zero      // 还没进窗口时 = 弹出层自己的原点（layoutSubviews 时再排一次）
        b.frame = frame(cell: cell, labelSize: b.bounds.size, style: s, pixel: b.window?.screen.scale ?? UIScreen.main.scale, origin: o)
    }
}
#endif
