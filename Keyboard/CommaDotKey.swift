import Foundation
#if canImport(UIKit)
import UIKit
import CoreText
#endif

/// 2026-12-13（用户 12:38 / 12:41 / 12:42 / 12:44）英文键盘右下「? , .」键、中文键盘同位置「？ ，。」键重做
///（三款共用，逐字节一致；单元测试 tools/test/commadot 只编译 Foundation 部分）。只改键面绘制，点按 / 上划 / 长按都不变。
/// 原来：英文是 Georgia-Bold 的「,.」整串画成一张图（粗墨点、左右不对称）；中文是 UILabel 写「，。」（全角字形在字框左半边，。偏右贴边，
/// 两字上平齐），问号是角上的副字（全角 ？ 偏左）。现在三个字都用系统字体 Regular 的文字字形，按字形墨迹排成一张模板图（颜色 = 按键文字色）：
///  · 问号在上、水平居中（按墨迹），灰色副字（不透明度 0.6，同原来副字），由原来副字 10pt 略放大到 12pt（英文、中文都是，用户 12:44 / 12:45）；
///  · 逗号、句号在下一行，字号相同：英文按问号算（逗号字形高 = 问号字形高 × 1.1，不超过字母键小写字号、字重 Regular 比字母键 0.1 轻），
///    中文仍 21pt（不改）；逗号的中间横（字形上下中线）对齐句点的中间（不是顶部平齐）；
///  · 上下留空对称：问号墨迹到键顶 = 逗号句号墨迹到键底；两排之间收紧（问号字形高的 0.3 倍，至少 1.5pt）；
///  · 左右留空对称：逗号墨迹到键左 = 句号墨迹到键右（两字整体以问号中线为轴居中），两字之间留固定空隙。
///  · 自定义了快捷标点（键面不是默认的「,.」/「，。」）的照旧写字，不经这里。
enum CommaDot {
    /// 字形墨迹范围：基线原点、y 向上（同 CTLineGetBoundsWithOptions(.useGlyphPathBounds)）
    struct Ink: Equatable {
        var minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat
        var midX: CGFloat { (minX + maxX) / 2 }
        var midY: CGFloat { (minY + maxY) / 2 }
        var width: CGFloat { maxX - minX }
        var height: CGFloat { maxY - minY }
        func scaled(_ k: CGFloat) -> Ink { Ink(minX: minX * k, maxX: maxX * k, minY: minY * k, maxY: maxY * k) }
    }

    /// 一种键面
    struct Style: Equatable {
        var comma: String, dot: String, question: String
        var questionSize: CGFloat    // 问号字号
        var fixedSize: CGFloat?      // 逗号句号字号；nil = 按 mainSize 算
        var gapRatio: CGFloat        // 逗号与句号墨迹之间的空隙 = 字号 × gapRatio
        static let english = Style(comma: ",", dot: ".", question: "?", questionSize: 12, fixedSize: nil, gapRatio: 0.22)
        /// 中文：，。字号 = 原来 .punct 的 21pt × 缩放（不改）；？ 12pt
        static func chinese(size: CGFloat) -> Style {
            Style(comma: "\u{FF0C}", dot: "\u{3002}", question: "\u{FF1F}", questionSize: 12, fixedSize: size, gapRatio: 0.3)
        }
    }

    /// 逗号字形高 / 问号字形高（英文）
    static let overQuestion: CGFloat = 1.1
    /// 问号的不透明度（同原来副字）
    static let questionAlpha: CGFloat = 0.6
    /// 问号比上下对称位置再往上提（用户 13:46：问号可以略提高一点）
    static let questionLift: CGFloat = 2

    /// 英文主字字号：逗号字形高 = 问号字形高 × 1.1；commaPerPoint = 1pt 字号时逗号字形高；不超过 letterSize（字母键小写字号）
    static func mainSize(questionInkHeight q: CGFloat, commaPerPoint c: CGFloat, letterSize: CGFloat) -> CGFloat {
        guard c > 0, q > 0 else { return letterSize }
        return min(letterSize, q * overQuestion / c)
    }

    /// 两排之间（问号墨迹下沿到逗号句号墨迹上沿）
    static func rowGap(questionInkHeight q: CGFloat) -> CGFloat { max(1.5, q * 0.3) }

    /// 三个字的基线原点（键坐标，y 向下）
    struct Placement: Equatable { var question: CGPoint, comma: CGPoint, dot: CGPoint }

    /// 排版：问号墨迹到键顶 = 逗号句号墨迹（两字按中线对齐后的整体）到键底；逗号墨迹到键左 = 句号墨迹到键右；问号墨迹水平居中
    static func layout(question q: Ink, comma c: Ink, dot d: Ink, keySize k: CGSize, innerGap: CGFloat) -> Placement {
        let rowHalf = max(c.height, d.height) / 2
        let gap = rowGap(questionInkHeight: q.height)
        let total = q.height + gap + rowHalf * 2
        let m = (k.height - total) / 2                 // 上下各留 m
        let cy = k.height - m - rowHalf                // 下一排墨迹中线
        let pairW = c.width + innerGap + d.width
        let left = (k.width - pairW) / 2               // 左右各留 left
        return Placement(question: CGPoint(x: k.width / 2 - q.midX, y: max(1, m - questionLift) + q.maxY),
                         comma: CGPoint(x: left - c.minX, y: cy + c.midY),
                         dot: CGPoint(x: left + c.width + innerGap - d.minX, y: cy + d.midY))
    }

    #if canImport(UIKit)
    static func ink(_ s: String, font: UIFont) -> Ink {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font]))
        let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        return Ink(minX: b.minX, maxX: b.maxX, minY: b.minY, maxY: b.maxY)
    }

    private static var cache: [String: UIImage] = [:]

    /// 键面图（整键大小、模板图，问号按 0.6 不透明度画）：size = 键的大小，letterSize = 字母键小写字号
    static func image(size: CGSize, style: Style, letterSize: CGFloat) -> UIImage? {
        guard size.width > 4, size.height > 4 else { return nil }
        let key = "\(size.width)x\(size.height)|\(style.comma)|\(style.fixedSize ?? 0)|\(style.questionSize)|\(letterSize)"
        if let i = cache[key] { return i }
        let qFont = UIFont.systemFont(ofSize: style.questionSize, weight: .regular)
        let qi = ink(style.question, font: qFont)
        let s: CGFloat
        if let f = style.fixedSize { s = f } else {
            let ref = UIFont.systemFont(ofSize: 100, weight: .regular)
            s = mainSize(questionInkHeight: qi.height, commaPerPoint: ink(style.comma, font: ref).height / 100, letterSize: letterSize)
        }
        let font = UIFont.systemFont(ofSize: s, weight: .regular)
        let ci = ink(style.comma, font: font), di = ink(style.dot, font: font)
        let p = layout(question: qi, comma: ci, dot: di, keySize: size, innerGap: s * style.gapRatio)
        let fmt = UIGraphicsImageRendererFormat.preferred(); fmt.opaque = false
        let img = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            let c = ctx.cgContext
            c.textMatrix = .identity
            c.translateBy(x: 0, y: size.height)
            c.scaleBy(x: 1, y: -1)                    // CoreText 坐标：y 向上
            for (str, f, o, a) in [(style.question, qFont, p.question, questionAlpha), (style.comma, font, p.comma, 1), (style.dot, font, p.dot, 1)] {
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: str, attributes: [.font: f]))
                c.setAlpha(a)
                c.textPosition = CGPoint(x: o.x, y: size.height - o.y)
                CTLineDraw(line, c)
            }
        }.withRenderingMode(.alwaysTemplate)
        if cache.count > 32 { cache.removeAll() }
        cache[key] = img
        return img
    }
    #endif
}
