import Foundation

/// 1.0.1 邻键纠错（交接包 同步参考/邻键纠错规格.txt，委托人 2026-11-19 定「先按你的做」）；2026-12-06 升级为「邻键矫正」（用户：照念青仓颉的做法）。
/// 只用 Foundation（不碰 UIKit），便于单元测试：tools/test/adjkey/main.swift。
///
/// 规则：
/// - 只在四码空码（和空码猜词同一判断：引擎 nq_locked4）时出；只 26 键，九宫格不做；一号 / 二号词库、临时拼音不做。
/// - 每个字母键记下触点：落在键宽外侧约 30%（`edgeRatio`）以内，就把那一侧同排紧挨的字母键当作“可能想按的键”。
/// - 四码里每次只换一个字母，换出来的四码必须是码表里真实的词条（`lookup` 只查内置码表，不含自造词）。试的先后：
///   1. 触点那一侧的邻键（离键边越近越先；同样近按编码位置先后）；
///   2. 其余位置同排左右邻键盲试（按位置先后，每位先左后右）；
///   3. 最后试上下相邻的键（iOS 26 键三排错位，`verticalNeighbors`）。
///   不换成 z（万能键）。不限个数（2026-12-06 去掉原来最多 2 个）；同一组里按码表原顺序；和猜词重复的不再列。
/// - 排在「猜」前面，带「邻」标记；编码栏把换掉的那一码标红。不自动上屏（和猜词一样等空格 / 点选 / 标点）。正常编码（不空码）完全不受影响。
/// - 2026-12-07（用户定）扩到有重码的三码、四码（二码不做）：候选（含猜词库补词）≤ 5 个时，在 正确候选 → 猜词库 之后、拼字之前接「邻」，
///   不挤掉正确候选；三码（短码）只试触点那一侧的邻键（`sideOnly`），四码照上面全试。「邻键矫正」开关（adjFix，默认开）关掉就都不出。
struct AdjTap: Equatable {
    /// 打进去的字母（小写 a～z）
    let letter: Character
    /// 同一排左 / 右紧挨着的字母键（不是字母键或没有 = nil）
    let left: Character?
    let right: Character?
    /// -1 = 触点在左边缘区（含键左边的缝），1 = 右边缘区，0 = 键中间
    let side: Int
    /// 离那一侧键边多近（0 = 正好在边上或在缝里，越大越靠里；中间 = 1）
    let depth: Double

    /// 这一侧的邻键（side = 0 或那边没有字母键 = nil）
    var neighbor: Character? { side < 0 ? left : (side > 0 ? right : nil) }
}

enum AdjacentKey {
    /// 键宽外侧约 30% 才试那一侧的邻键（规格原文）
    static let edgeRatio = 0.3
    /// 最多几个「邻」词（2026-12-06：不限个数）
    static let maxResults = Int.max
    /// 记录最多留几个按键（只用最后 4 个）
    static let trailMax = 8
    /// 2026-12-07：最短几码起试（三码；二码不做）
    static let minLen = 3

    /// 触点 x、键框 minX / width（同一坐标系）→ 这一下按在哪一侧的边缘区
    static func tap(letter: Character, x: Double, minX: Double, width: Double, left: Character?, right: Character?) -> AdjTap {
        let l = Character(letter.lowercased())
        guard width.isFinite, width > 1, x.isFinite, minX.isFinite else { return AdjTap(letter: l, left: left, right: right, side: 0, depth: 1) }
        let rel = (x - minX) / width                     // 0 = 左边，1 = 右边；缝里 < 0 或 > 1
        if rel <= edgeRatio { return AdjTap(letter: l, left: left, right: right, side: -1, depth: max(0, rel)) }
        if rel >= 1 - edgeRatio { return AdjTap(letter: l, left: left, right: right, side: 1, depth: max(0, 1 - rel)) }
        return AdjTap(letter: l, left: left, right: right, side: 0, depth: 1)
    }

    static func isLetter(_ c: Character?) -> Bool {
        guard let c, let a = c.asciiValue else { return false }
        return a >= 97 && a <= 122
    }

    /// 最后 4 个按键的字母和引擎的四码一样才算（中间退格重打、长按 / 上滑出的字母、粘贴等对不上 → nil，不出「邻」）
    static func aligned(code: String, taps: [AdjTap]) -> [AdjTap]? {
        let c = Array(code.lowercased())
        guard c.count >= minLen, c.count <= 4, c.allSatisfy({ isLetter($0) }), taps.count >= c.count else { return nil }
        let last = Array(taps.suffix(c.count))
        return zip(last, c).allSatisfy { $0.letter == $1 } ? last : nil
    }

    /// iOS 26 键三排（同一排左右紧挨才算左右邻键）
    static let rows: [[Character]] = [Array("qwertyuiop"), Array("asdfghjkl"), Array("zxcvbnm")]

    /// 同一排左 / 右紧挨着的字母键
    static func rowNeighbors(_ c: Character) -> (left: Character?, right: Character?) {
        let l = Character(c.lowercased())
        for r in rows {
            if let i = r.firstIndex(of: l) { return (i > 0 ? r[i - 1] : nil, i + 1 < r.count ? r[i + 1] : nil) }
        }
        return (nil, nil)
    }

    /// 上下相邻：iOS 26 键三排错位（第二排右移半键、第三排右移一键半），上一排 / 下一排水平距离不超过半键的字母键
    /// （如 i 的下面是 j、k；h 的上面是 y、u，下面是 b；z 不算）
    static func verticalNeighbors(_ c: Character) -> [Character] {
        let l = Character(c.lowercased())
        let off: [Double] = [0, 0.5, 1.5]
        guard let r = rows.firstIndex(where: { $0.contains(l) }), let i = rows[r].firstIndex(of: l) else { return [] }
        let x = Double(i) + off[r]
        var out: [Character] = []
        for rr in [r - 1, r + 1] where rr >= 0 && rr < rows.count {
            for (j, k) in rows[rr].enumerated() where k != "z" && abs(Double(j) + off[rr] - x) <= 0.6 { out.append(k) }
        }
        return out
    }

    struct Try: Equatable {
        let code: String
        /// 换的是第几码（0 起）
        let pos: Int
        /// true = 触点那一侧的邻键；false = 盲试
        let side: Bool
        /// true = 上下相邻（盲试，排在左右之后）
        var vertical: Bool = false
    }

    /// 要试的邻码：先触点那一侧（离键边越近越先，同样近按位置先后），再左右盲试（按位置先后，每位先左后右），再上下盲试。
    /// 三、四码纯字母；不换成 z；不含原码、不重复。按键记录对不上（aligned = nil）时只盲试。
    /// sideOnly（2026-12-07，短码）：只试触点那一侧的邻键，不盲试；按键记录对不上就什么都不试
    static func tries(code: String, taps: [AdjTap]?, sideOnly: Bool = false) -> [Try] {
        let c = Array(code.lowercased())
        guard c.count >= minLen, c.count <= 4, c.allSatisfy({ isLetter($0) }) else { return [] }
        var out: [Try] = [], seen = Set<String>()
        func add(_ i: Int, _ n: Character?, side: Bool, vertical: Bool = false) {
            guard let n, isLetter(n), n != "z", n != c[i] else { return }
            var x = c; x[i] = n
            let s = String(x)
            if seen.insert(s).inserted { out.append(Try(code: s, pos: i, side: side, vertical: vertical)) }
        }
        if let t = taps.flatMap({ aligned(code: code, taps: $0) }) {
            let order = t.enumerated().filter { $0.element.neighbor != nil }
                .sorted { $0.element.depth != $1.element.depth ? $0.element.depth < $1.element.depth : $0.offset < $1.offset }
            for (i, tp) in order { add(i, tp.neighbor, side: true) }
        }
        if sideOnly { return out }
        for i in 0..<c.count {
            let nb = rowNeighbors(c[i])
            add(i, nb.left, side: false)
            add(i, nb.right, side: false)
        }
        for i in 0..<c.count {
            for v in verticalNeighbors(c[i]) { add(i, v, side: false, vertical: true) }
        }
        return out
    }

    /// 换一个邻键后的四码（tries 的编码，同样的先后）
    static func candidateCodes(code: String, taps: [AdjTap]) -> [String] { tries(code: code, taps: taps).map { $0.code } }

    /// lookup(四码) = 内置码表里编码正好是它的词（码表顺序）。exclude = 已在候选里的（猜词），不重复列。
    /// 返回：词、换过邻键后的编码、换的是第几码（编码栏标红用）。先后 = tries 的先后，同一码里按码表顺序；不限个数
    static func pick(code: String, taps: [AdjTap], exclude: Set<String> = [], sideOnly: Bool = false, lookup: (String) -> [String]) -> [(word: String, code: String, pos: Int)] {
        var out: [(word: String, code: String, pos: Int)] = []
        var seen = exclude
        for t in tries(code: code, taps: taps, sideOnly: sideOnly) {
            for w in lookup(t.code) where !w.isEmpty && seen.insert(w).inserted {
                out.append((w, t.code, t.pos))
                if out.count >= maxResults { return out }
            }
        }
        return out
    }
}

/// 键盘控制器里记最近的按键（只记 26 键中文五笔打进编码的字母）
struct AdjTrail {
    private(set) var taps: [AdjTap] = []
    /// 新编码开始（引擎没在打编码时按第一个字母）先清空
    mutating func add(_ t: AdjTap, newCode: Bool) {
        if newCode { taps.removeAll() }
        taps.append(t)
        if taps.count > AdjacentKey.trailMax { taps.removeFirst(taps.count - AdjacentKey.trailMax) }
    }
    mutating func removeLast() { if !taps.isEmpty { taps.removeLast() } }
    mutating func clear() { taps.removeAll() }
}
