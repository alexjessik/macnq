import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif   // Linux（tests-linux.yml）：CGFloat / CGRect 在 Foundation 里

/// 2026-12-12（用户）：iPhone 竖屏字母区几何对齐系统原生键盘（英文 / 拼音 / 五笔原生键位相同）。
/// 念青五笔、念青拼音、念青仓颉三个仓库共用这一个文件，内容一致——改一处，三个仓库同步。
///
/// 范围：只 iPhone 竖屏字母页——前三行字母键（含 ⇧ / ⌫）每键 x、y、宽、高；底行的 y、高、左右边距、键缝（键个数和宽度按我们
/// 自己的单位宽度）；圆角；键底细阴影；按键区高度（从键盘底边往上对齐）。横屏、iPad、Duo 内屏、123 / 符号 / 表情页的排法、
/// 候选栏、字号字体键色都不走这里。
///
/// 数值来自模拟器截图实测（tools/shots/shot_native.py、native_measure.py；公开截图仓库 aabDed/test），见 docs/native-geom/：
///  横向（公式，各档实测误差 ≤ 1 像素）：
///   · 经典（iOS 18 及以下）屏宽 < 414：左右边距 3，键位 = 屏宽 / 10；屏宽 ≥ 414：边距 4，键位 = (屏宽 − 2) / 10；键缝 6；
///   · 玻璃（iOS 26 起）：边距 6.5，键位 = (屏宽 − 7) / 10，键缝 6；
///   · 字母键宽 = 键位 − 6；第二行退半个键位居中；第三行 ⇧ 贴左边距、⌫ 贴右边距（宽见表），Z～M 居中（Z 在 S 下）。
///  竖向（实测表，按 屏宽 × 屏高 × 系统）：行距、键高、最后一行底边到我们按键区底边的距离；第一行顶到按键区顶固定 8。
///   iOS 27 起的全面屏小屏（375×812、390、393、402），原生最后一行会伸到第三方键盘底边以下 4pt（系统给第三方键盘的
///   地球 / 话筒条比原生的高，根视图以外又会被裁掉），这几档前三行仍按原生，底行截在区内（矮 4pt）。
///  圆角：都是连续曲线（cornerCurve .continuous）——经典 5、玻璃 8（2026-12-12 截图逐行轮廓对照：原生和合成的连续 5 / 连续 8
///  每 1pt 行缩进差 ≤ 0.1pt；圆弧 5 / 连续 8.5 都差得更多）；阴影：经典有 1pt 键底阴影，玻璃没有。
///  （圆弧拟合量出「4.75 / 5.08」那次的差是量法：键 x 不在像素上时边缘抗锯齿把拟合半径拉小；像素对齐的键量出来和原生同为 5.08。）
///  像素取整（frames 传 scale，2026-12-12 第二轮，逐键对照模拟器截图）：
///   · 玻璃：每键左右边、上下边各自四舍五入到像素（原生就是这样，11 档实测逐键差 0）；
///   · 经典：左边四舍五入到像素、宽向下取整到像素（原生键宽都是去尾的，如 36.4 → 36.33）；
///     大屏（≥ 414）字母行最后一个键左边比公式多 1/3pt（宽少 1/3，右边不动）；414×896 右边再收 1/3pt（表里 lastRightInset）
///     ——原生 414 宽这个键 2 倍屏（iPhone 11 / XR）和 3 倍屏（11 Pro Max / XS Max）都是 374.33～409.67；2 倍屏上它本身不在像素上，不取整；
///     小屏（< 414）9 键行（A～L）和 Z～M：左四个（A～F / Z～C）再往左 0.25、右边的往右 0.25（原生中间那道缝宽 0.5，各档实测）；
///   · 第二行（A～L）在经典大屏上原生本身就往右偏 0.5（A 左 25.67、L 右 403.33，428 宽），不是对称的，nineShift 照抄。
///
/// 纯计算、不依赖 UIKit：单元测试 tools/test/nativegeom（Linux 能跑，对照 tools/test/nativegeom/table.csv）。
enum NativeGeometry {
    enum Era: Equatable {
        case classic        // iOS 18 及以下（iOS 19～25 不存在）
        case glass          // iOS 26 起
    }
    static func era(osMajor: Int) -> Era { osMajor >= 26 ? .glass : .classic }

    /// 一个机型档 × 系统的数值（单位 pt）
    struct Metrics: Equatable {
        let width: CGFloat
        let side: CGFloat         // 第一行第一个键左边 = 最后一个键右边到屏幕右边；底行左右边距同
        let pitch: CGFloat        // 一个键位（键宽 + 键缝）
        let gap: CGFloat          // 字母行键缝
        let bottomGap: CGFloat    // 底行键缝
        let keyW: CGFloat         // 字母键宽（字母行首尾两个键另加 edge）
        let edge: CGFloat         // 经典大屏（≥ 414）字母行首尾键比中间的宽 1
        let nineShift: CGFloat    // 经典大屏：9 键行（A～L）和 Z～M 比居中再往右 0.5（实测）
        let shiftW: CGFloat       // ⇧ / ⌫ 宽（我们第三行左边的「符」和 ⇧ 同位置同宽）
        let keyH: CGFloat         // 键高
        let rowPitch: CGFloat     // 行距（上一行顶到下一行顶）
        let top: CGFloat          // 第一行顶到按键区顶
        let bottom: CGFloat       // 最后一行底边到按键区底边（负 = 原生伸出区外，我们截在区内）
        let radius: CGFloat
        let continuousCorners: Bool
        let shadow: Bool          // 键底 1pt 细阴影
        var glassSnap: Bool = false        // 玻璃：左右上下边各自四舍五入到像素；经典：左边四舍五入、宽去尾（见文件头）
        var lastTrim: CGFloat = 0          // 经典大屏：字母行最后一个键左边多收（1/3pt）
        var nineSplit: CGFloat = 0         // 经典小屏：9 键行左四个往左、其余往右（0.25pt）
        var bottomRightInset: CGFloat = 0  // 底行右端再往里（见 Measured）
        var lastRightInset: CGFloat = 0    // 字母行末键右边再往里（见 Measured）
        /// 原生的按键区高度（rows 行，含第一行上面的 8）。取整：从底往上排，取整只动最上面的空白
        func areaHeight(rows: Int) -> CGFloat {
            (top + CGFloat(max(1, rows) - 1) * rowPitch + keyH + bottom).rounded()
        }
    }

    /// 屏幕高宽比 > 2 = 全面屏（有底部横条，系统在第三方键盘下面另画地球 / 话筒条）
    static func hasHomeIndicator(screenWidth w: CGFloat, screenHeight h: CGFloat) -> Bool {
        min(w, h) > 0 && max(w, h) / min(w, h) > 2
    }

    /// 是否走原生几何：iPhone、竖屏、屏宽 300～500（Duo 内屏等宽屏不走）
    static func applies(isPad: Bool, screenWidth w: CGFloat, screenHeight h: CGFloat) -> Bool {
        !isPad && w < h && w >= 300 && w <= 500
    }

    /// 实测表的一行：竖向数值 + ⇧ 宽。key = 屏宽 × 屏高（竖屏点数）
    struct Measured {
        let rowPitch: CGFloat; let keyH: CGFloat; let bottom: CGFloat; let shiftW: CGFloat
        var bottomRightInset: CGFloat = 0   // 底行最右键右边比边距再往里（经典 13 mini 实测 0.5）
        var lastRightInset: CGFloat = 0     // 字母行最后一个键右边比边距再往里（经典 414×896 实测 1/3，2x / 3x 都是）
    }
    struct Key: Hashable { let w: Int; let h: Int }

    /// 经典（iOS 18.6 模拟器实测）
    static let classicTable: [Key: Measured] = [
        Key(w: 375, h: 667): Measured(rowPitch: 54, keyH: 42, bottom: 4, shiftW: 42),
        Key(w: 375, h: 812): Measured(rowPitch: 54, keyH: 42, bottom: 4, shiftW: 42, bottomRightInset: 0.5),
        Key(w: 390, h: 844): Measured(rowPitch: 54, keyH: 42, bottom: 4, shiftW: 44),
        Key(w: 393, h: 852): Measured(rowPitch: 54, keyH: 42, bottom: 4, shiftW: 44.33),
        Key(w: 402, h: 874): Measured(rowPitch: 54, keyH: 42, bottom: 4, shiftW: 45.33),
        Key(w: 414, h: 896): Measured(rowPitch: 56, keyH: 45, bottom: 5, shiftW: 45, lastRightInset: 1.0 / 3),
        Key(w: 428, h: 926): Measured(rowPitch: 56, keyH: 45, bottom: 5, shiftW: 46.67),
        Key(w: 430, h: 932): Measured(rowPitch: 56, keyH: 45, bottom: 5, shiftW: 47),
        Key(w: 440, h: 956): Measured(rowPitch: 56, keyH: 45, bottom: 5, shiftW: 48.33),
    ]
    /// 玻璃 iOS 26（iOS 26.5 模拟器实测；375×667、402×874 另有 26.2 实测，相同）。和 iOS 27 的差别：全面屏小屏底行不伸出（底距 3；mini 2.6），
    /// 大屏（≥ 414）末行底距 5（27 是 7）
    static let glass26Table: [Key: Measured] = [
        Key(w: 375, h: 667): Measured(rowPitch: 54, keyH: 42, bottom: 4, shiftW: 42),
        Key(w: 375, h: 812): Measured(rowPitch: 56.25, keyH: 45.33, bottom: 2.6, shiftW: 41.83),
        Key(w: 390, h: 844): Measured(rowPitch: 54, keyH: 43, bottom: 3, shiftW: 43.83),
        Key(w: 393, h: 852): Measured(rowPitch: 54, keyH: 43, bottom: 3, shiftW: 44.17),
        Key(w: 402, h: 874): Measured(rowPitch: 54, keyH: 43, bottom: 3, shiftW: 45.5),
        Key(w: 414, h: 896): Measured(rowPitch: 56, keyH: 45, bottom: 5, shiftW: 47),
        Key(w: 420, h: 912): Measured(rowPitch: 56, keyH: 45, bottom: 5, shiftW: 47.83),
        Key(w: 428, h: 926): Measured(rowPitch: 56, keyH: 45, bottom: 5, shiftW: 48.83),
        Key(w: 430, h: 932): Measured(rowPitch: 56, keyH: 45, bottom: 5, shiftW: 48.83),
        Key(w: 440, h: 956): Measured(rowPitch: 56, keyH: 45, bottom: 5, shiftW: 50.17),
    ]
    /// 玻璃 iOS 27 起（iOS 27.2 模拟器实测）
    static let glass27Table: [Key: Measured] = [
        Key(w: 375, h: 667): Measured(rowPitch: 54, keyH: 42, bottom: 4, shiftW: 42),
        Key(w: 375, h: 812): Measured(rowPitch: 56.25, keyH: 45.33, bottom: -4.5, shiftW: 41.83),
        Key(w: 390, h: 844): Measured(rowPitch: 54, keyH: 43, bottom: -4, shiftW: 43.83),
        Key(w: 393, h: 852): Measured(rowPitch: 54, keyH: 43, bottom: -4, shiftW: 44.17),
        Key(w: 402, h: 874): Measured(rowPitch: 54, keyH: 43, bottom: -4, shiftW: 45.5),
        Key(w: 414, h: 896): Measured(rowPitch: 56, keyH: 45, bottom: 7, shiftW: 47),
        Key(w: 420, h: 912): Measured(rowPitch: 56, keyH: 45, bottom: 7, shiftW: 47.83),
        Key(w: 428, h: 926): Measured(rowPitch: 56, keyH: 45, bottom: 7, shiftW: 48.83),
        Key(w: 430, h: 932): Measured(rowPitch: 56, keyH: 45, bottom: 7, shiftW: 48.83),
        Key(w: 440, h: 956): Measured(rowPitch: 56, keyH: 45, bottom: 7, shiftW: 50.17),
    ]

    /// 表里没有的机型：同类（经典 / 玻璃、全面屏与否）里屏宽最近的一档；再没有就按小屏数值
    static func lookup(_ t: [Key: Measured], w: CGFloat, h: CGFloat) -> Measured? {
        let wi = Int(w.rounded()), hi = Int(h.rounded())
        if let m = t[Key(w: wi, h: hi)] { return m }
        let home = hasHomeIndicator(screenWidth: w, screenHeight: h)
        let same = t.filter { hasHomeIndicator(screenWidth: CGFloat($0.key.w), screenHeight: CGFloat($0.key.h)) == home }
        let pool = same.isEmpty ? t : same
        return pool.min { a, b in
            let da = abs(a.key.w - wi), db = abs(b.key.w - wi)
            return da != db ? da < db : abs(a.key.h - hi) < abs(b.key.h - hi)
        }?.value
    }

    static func metrics(screenWidth W: CGFloat, screenHeight H: CGFloat, osMajor: Int) -> Metrics {
        let gap: CGFloat = 6
        switch era(osMajor: osMajor) {
        case .classic:
            let big = W >= 414
            let side: CGFloat = big ? 4 : 3, edge: CGFloat = big ? 1 : 0
            let keyW = (W - 2 * side - 9 * gap - 2 * edge) / 10
            let pitch = keyW + gap
            let m = lookup(classicTable, w: W, h: H)
            return Metrics(width: W, side: side, pitch: pitch, gap: gap, bottomGap: big ? 5 : 6, keyW: keyW, edge: edge, nineShift: big ? 0.5 : 0,
                           shiftW: m?.shiftW ?? (keyW * 4 / 3), keyH: m?.keyH ?? 42, rowPitch: m?.rowPitch ?? 54,
                           top: 8, bottom: m?.bottom ?? 4, radius: 5, continuousCorners: true, shadow: true,
                           glassSnap: false, lastTrim: big ? 1.0 / 3 : 0, nineSplit: big ? 0 : 0.25, bottomRightInset: m?.bottomRightInset ?? 0,
                           lastRightInset: m?.lastRightInset ?? 0)
        case .glass:
            let side: CGFloat = 6.5
            let pitch = (W - 2 * side + gap) / 10
            let keyW = pitch - gap
            let m = lookup(osMajor >= 27 ? glass27Table : glass26Table, w: W, h: H)
            return Metrics(width: W, side: side, pitch: pitch, gap: gap, bottomGap: gap, keyW: keyW, edge: 0, nineShift: 0,
                           shiftW: m?.shiftW ?? (keyW * 1.2308 + 4.09), keyH: m?.keyH ?? 43, rowPitch: m?.rowPitch ?? 54,
                           top: 8, bottom: m?.bottom ?? 3, radius: 8, continuousCorners: true, shadow: false,
                           glassSnap: true, lastTrim: 0, nineSplit: 0)
        }
    }

    /// 一行的类型
    enum RowKind: Equatable {
        case letters        // 全是字母键（宽 1）：按键位排，不足 10 个居中（第二行 A～L 退半个键位）
        case shiftRow       // 首 ⇧（或「符」）、尾 ⌫、中间字母：⇧ 贴左边距、⌫ 贴右边距（宽都是 shiftW），字母居中
        case bottom         // 底行：按我们自己的单位宽度排（单位 = 字母键宽，宽键吃掉中间的缝），左右边距、键缝按原生，多的平分
    }

    /// 按键区（宽 W、高 H）里每个键的位置。rows[i] = 第 i 行每个键的单位宽度；kinds[i] = 第 i 行类型（最后一行通常是 .bottom）。
    /// 竖向从下往上排：最后一行底边 = H − bottom。H 不等于原生高度（设置里的「键盘高度」倍数）时竖向数值按比例缩放，横向不变。
    /// 返回和 rows 同形状的 frame；某行排不下（不该发生）时返回 nil，由调用方按旧办法排。
    /// scale = 屏幕像素倍数（UIScreen / traitCollection.displayScale，2 或 3）：按原生的规则取整到像素（见文件头）；0 = 不取整（只给单测看公式）。
    static func frames(width W: CGFloat, height H: CGFloat, rows: [[CGFloat]], kinds: [RowKind], metrics m: Metrics, scale: CGFloat = 0) -> [[CGRect]]? {
        guard rows.count == kinds.count, !rows.isEmpty, W > 0, H > 0 else { return nil }
        let n = rows.count
        let s = H / m.areaHeight(rows: n)
        let rowPitch = m.rowPitch * s, keyH = m.keyH * s
        let lastY = H - m.bottom * s - keyH
        var out: [[CGRect]] = []
        for (ri, row) in rows.enumerated() {
            let y = lastY - CGFloat(n - 1 - ri) * rowPitch
            let h = max(1, min(keyH, H - y))           // iOS 27 全面屏小屏：底行截在区内
            var fs: [CGRect] = []
            /// 一个键：按 scale 取整后放进 fs。keep = 不取整横向（经典 2 倍屏大屏末键，原生本身不在像素上）
            func put(_ x: CGFloat, _ w: CGFloat, keep: Bool = false, edges: Bool = false) {
                fs.append(snap(CGRect(x: x, y: y, width: w, height: h), m: m, scale: scale, keepX: keep, edges: edges))
            }
            switch kinds[ri] {
            case .letters:
                let cnt = row.count
                let x0 = (W - (CGFloat(cnt) * m.pitch - m.gap + (cnt > 1 ? 2 * m.edge : 0))) / 2 + (cnt == 9 ? m.nineShift : 0)
                for i in row.indices {
                    var x = x0 + CGFloat(i) * m.pitch + (i > 0 ? m.edge : 0)
                    var w = m.keyW + ((i == 0 || i == cnt - 1) && cnt > 1 ? m.edge : 0)
                    if cnt == 9 && m.nineSplit != 0 { x += i < 4 ? -m.nineSplit : m.nineSplit }
                    if i == cnt - 1 && cnt > 1 && m.lastTrim > 0 {
                        x += m.lastTrim; w -= m.lastTrim + m.lastRightInset
                        // 2 倍屏：1/3pt 不在像素上，原生也就画在 1/3 上（抗锯齿），照抄不取整
                        if scale > 0 && scale < 2.5 { put(x, w, keep: true); continue }
                    }
                    put(x, w)
                }
            case .shiftRow:
                guard row.count >= 3 else { return nil }
                let mid = row.count - 2
                let midW = CGFloat(mid) * m.pitch - m.gap
                // 7 个字母（Z～M）：Z 对齐第二行（9 键居中）的第二个键 S；别的个数居中
                let x0 = mid == 7 ? (W - (9 * m.pitch - m.gap + 2 * m.edge)) / 2 + m.nineShift + m.pitch + m.edge : (W - midW) / 2
                guard x0 >= m.side + m.shiftW + m.gap - 0.01 else { return nil }
                put(m.side, m.shiftW)
                for i in 0..<mid {
                    // Z～C 是第二行的第 2～4 个键（左半），V～M 是第 5～8 个（右半）
                    let split: CGFloat = mid == 7 && m.nineSplit != 0 ? (i < 3 ? -m.nineSplit : m.nineSplit) : 0
                    put(x0 + CGFloat(i) * m.pitch + split, m.keyW)
                }
                put(W - m.side - m.shiftW, m.shiftW)
            case .bottom:
                let units = row.reduce(0, +)
                let rowW = units * m.keyW + (units - 1) * m.gap
                let avail = W - 2 * m.side - m.bottomRightInset - (CGFloat(row.count) - 1) * (m.bottomGap - m.gap)
                let stretch = (avail - rowW) / CGFloat(max(1, row.count))
                var x = m.side
                for u in row {
                    let w = u * m.keyW + (u - 1) * m.gap + stretch
                    guard w > 4 else { return nil }
                    put(x, w, edges: true)          // 底行（键是我们自己的）：左右边各自四舍五入，两端仍贴边距
                    x += w + m.bottomGap
                }
            }
            out.append(fs)
        }
        return out
    }

    /// 取整到像素（scale ≤ 0 不动）。竖向：上下边四舍五入（经典的数值本来就是整点）；横向见文件头
    static func snap(_ r: CGRect, m: Metrics, scale s: CGFloat, keepX: Bool = false, edges: Bool = false) -> CGRect {
        guard s > 0 else { return r }
        func rd(_ v: CGFloat) -> CGFloat { (v * s + 0.5).rounded(.down) / s }
        let y0 = rd(r.minY), y1 = rd(r.maxY)
        var x0 = r.minX, x1 = r.maxX
        if !keepX {
            if m.glassSnap || edges { x0 = rd(r.minX); x1 = rd(r.maxX) }
            else { x0 = rd(r.minX); x1 = x0 + (r.width * s + 0.05).rounded(.down) / s }   // +0.05 像素：表里 44.33 之类是 133/3 的近似
        }
        return CGRect(x: x0, y: y0, width: max(1 / s, x1 - x0), height: max(1 / s, y1 - y0))
    }
}
