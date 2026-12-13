import Foundation

/// 1.0.1 鄰鍵糾錯（交接包 同步參考/鄰鍵糾錯規格.txt，委託人 2026-11-19 定「先按你的做」）。
/// 只用 Foundation（不碰 UIKit），便於單元測試：tools/test/adjkey/main.swift。
///
/// 規則：
/// - 只在四碼空碼（和空碼猜詞同一判斷：引擎 nq_locked4）時出；只 26 鍵，九宮格不做；一號 / 二號詞庫、臨時拼音不做。
/// - 每個字母鍵記下觸點：落在鍵寬外側約 30%（`edgeRatio`）以內，才把那一側同排緊挨的字母鍵當作“可能想按的鍵”；
///   按在鍵中間（左右各 30% 以外）不試，和現在一樣只有「猜」。
/// - 四碼裏每次只換一個字母（換成它那一側的鄰鍵），換出來的四碼必須是碼表裏真實的詞條（`lookup` 只查內置碼表，不含自造詞）。
///   離鍵邊越近的先試；同樣近按編碼位置先後。最多 `maxResults`（2）個詞；和猜詞重複的不再列。
/// - 排在「猜」前面，帶「鄰」標記；不自動上屏（和猜詞一樣等空格 / 點選 / 標點）。正常編碼（不空碼）完全不受影響。
struct AdjTap: Equatable {
    /// 打進去的字母（小寫 a～z）
    let letter: Character
    /// 同一排左 / 右緊挨着的字母鍵（不是字母鍵或沒有 = nil）
    let left: Character?
    let right: Character?
    /// -1 = 觸點在左邊緣區（含鍵左邊的縫），1 = 右邊緣區，0 = 鍵中間
    let side: Int
    /// 離那一側鍵邊多近（0 = 正好在邊上或在縫裏，越大越靠裏；中間 = 1）
    let depth: Double

    /// 這一側的鄰鍵（side = 0 或那邊沒有字母鍵 = nil）
    var neighbor: Character? { side < 0 ? left : (side > 0 ? right : nil) }
}

enum AdjacentKey {
    /// 鍵寬外側約 30% 才試那一側的鄰鍵（規格原文）
    static let edgeRatio = 0.3
    /// 最多幾個「鄰」詞
    static let maxResults = 2
    /// 記錄最多留幾個按鍵（只用最後 4 個）
    static let trailMax = 8

    /// 觸點 x、鍵框 minX / width（同一座標系）→ 這一下按在哪一側的邊緣區
    static func tap(letter: Character, x: Double, minX: Double, width: Double, left: Character?, right: Character?) -> AdjTap {
        let l = Character(letter.lowercased())
        guard width.isFinite, width > 1, x.isFinite, minX.isFinite else { return AdjTap(letter: l, left: left, right: right, side: 0, depth: 1) }
        let rel = (x - minX) / width                     // 0 = 左邊，1 = 右邊；縫裏 < 0 或 > 1
        if rel <= edgeRatio { return AdjTap(letter: l, left: left, right: right, side: -1, depth: max(0, rel)) }
        if rel >= 1 - edgeRatio { return AdjTap(letter: l, left: left, right: right, side: 1, depth: max(0, 1 - rel)) }
        return AdjTap(letter: l, left: left, right: right, side: 0, depth: 1)
    }

    static func isLetter(_ c: Character?) -> Bool {
        guard let c, let a = c.asciiValue else { return false }
        return a >= 97 && a <= 122
    }

    /// 最後 4 個按鍵的字母和引擎的四碼一樣才算（中間退格重打、長按 / 上滑出的字母、粘貼等對不上 → nil，不出「鄰」）
    static func aligned(code: String, taps: [AdjTap]) -> [AdjTap]? {
        let c = Array(code.lowercased())
        guard c.count == 4, c.allSatisfy({ isLetter($0) }), taps.count >= 4 else { return nil }
        let last = Array(taps.suffix(4))
        return zip(last, c).allSatisfy { $0.letter == $1 } ? last : nil
    }

    /// 換一個鄰鍵後的四碼，離鍵邊越近的先；同樣近按位置先後。不含原碼，不重複
    static func candidateCodes(code: String, taps: [AdjTap]) -> [String] {
        guard let t = aligned(code: code, taps: taps) else { return [] }
        let c = Array(code.lowercased())
        var tries: [(depth: Double, pos: Int, code: String)] = []
        for (i, tp) in t.enumerated() {
            guard let n = tp.neighbor, isLetter(n), n != c[i] else { continue }
            var x = c; x[i] = n
            tries.append((tp.depth, i, String(x)))
        }
        tries.sort { $0.depth != $1.depth ? $0.depth < $1.depth : $0.pos < $1.pos }
        var seen = Set<String>(), out: [String] = []
        for t in tries where seen.insert(t.code).inserted { out.append(t.code) }
        return out
    }

    /// lookup(四碼) = 內置碼表裏編碼正好是它的詞（碼表順序）。exclude = 已在候選裏的（猜詞），不重複列
    static func pick(code: String, taps: [AdjTap], exclude: Set<String> = [], lookup: (String) -> [String]) -> [(word: String, code: String)] {
        var out: [(word: String, code: String)] = []
        var seen = exclude
        for c in candidateCodes(code: code, taps: taps) {
            for w in lookup(c) where !w.isEmpty && seen.insert(w).inserted {
                out.append((w, c))
                if out.count >= maxResults { return out }
            }
        }
        return out
    }
}

/// 鍵盤控制器裏記最近的按鍵（只記 26 鍵中文五筆打進編碼的字母）
struct AdjTrail {
    private(set) var taps: [AdjTap] = []
    /// 新編碼開始（引擎沒在打編碼時按第一個字母）先清空
    mutating func add(_ t: AdjTap, newCode: Bool) {
        if newCode { taps.removeAll() }
        taps.append(t)
        if taps.count > AdjacentKey.trailMax { taps.removeFirst(taps.count - AdjacentKey.trailMax) }
    }
    mutating func removeLast() { if !taps.isEmpty { taps.removeLast() } }
    /// 2026-12-06 空格上屏切分後只留新編碼的按鍵
    mutating func keepLast(_ n: Int) { if taps.count > n { taps.removeFirst(taps.count - n) } }
    mutating func clear() { taps.removeAll() }
}

// MARK: - 念青倉頡 鄰鍵矯正（用户 2026-12-05《倉頡邻键矫正方案_最终版》）
//
// 和上面五筆四碼的不同：
// - 碼長三至五碼（一、二碼不矫正）；五碼「沒有單字」就出（含只有詞的），三、四碼只在空碼鎖定時出（由控制器判斷）。
// - 含 z 的碼不矫正，也不把別的字母換成 z（z 是萬能鍵）。
// - 觸點那一側的鄰碼排前（離鍵邊越近越先），再把其餘位置左右兩邊都試（盲試）補在後，最後試上下相鄰（2026-12-05 加）。
// - 鄰字只取常用字（字頻表有的，按字頻排），鄰字在前、鄰詞在後；不限個數（用户 2026-12-05 改：原定最多 3 個）。
// - 2026-12-07（用户定，同五筆）：有重碼的四碼、五碼，正確候選 + 猜詞 ≤ 5 個時也試，「鄰」接在猜詞後面、補到一頁 10 個；
//   四碼（短碼）只試觸點那一側（sideOnly），四碼沒有字詞只有逐碼提示時全試，五碼全試（控制器 cjDupAdjacent）。
// 只讀碼表（lookup 由控制器給：內置碼表 = Core nq_exact_*，導入詞庫 = CjExactMap），Core 不改。
extension AdjacentKey {
    /// iOS 26 鍵三排（同一排左右緊挨才算鄰鍵）
    static let rows: [[Character]] = [Array("qwertyuiop"), Array("asdfghjkl"), Array("zxcvbnm")]
    /// 「鄰」最多幾個（鄰字 + 鄰詞）
    static let cjMaxAdj = Int.max
    /// 倉頡最短幾碼才矫正
    static let cjMinLen = 3
    /// 2026-12-07（用户定）：有重碼的碼從四碼起試（一至三碼不做；空碼仍從三碼起）
    static let cjDupMinLen = 4

    /// 同一排左 / 右緊挨着的字母鍵
    static func rowNeighbors(_ c: Character) -> (left: Character?, right: Character?) {
        let l = Character(c.lowercased())
        for r in rows {
            if let i = r.firstIndex(of: l) {
                return (i > 0 ? r[i - 1] : nil, i + 1 < r.count ? r[i + 1] : nil)
            }
        }
        return (nil, nil)
    }

    /// 上下相鄰（用户 2026-12-05 定「要加上」）：iOS 26 鍵三排錯位（第二排右移半鍵、第三排右移一鍵半），
    /// 上一排 / 下一排水平距離不超過半鍵的字母鍵（如 i 的下面是 j、k；h 的上面是 y、u，下面是 b；z 不算）。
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

    /// 倉頡：按鍵記錄從編碼第一碼起逐個對齊（AdjTrail 在新編碼開始時清空）。個數和字母都要一樣，否則 nil（只盲試）
    static func alignedPrefix(code: String, taps: [AdjTap]) -> [AdjTap]? {
        let c = Array(code.lowercased())
        guard !c.isEmpty, taps.count == c.count else { return nil }
        return zip(taps, c).allSatisfy { $0.letter == $1 } ? taps : nil
    }

    struct CjTry: Equatable {
        let code: String
        /// 換的是第幾碼（0 起）
        let pos: Int
        /// true = 觸點那一側的鄰鍵；false = 盲試
        let side: Bool
        /// true = 上下相鄰（盲試，排在左右之後）
        var vertical: Bool = false
    }

    /// 要試的鄰碼：先觸點那一側（離鍵邊越近越先，同樣近按位置先後），再左右盲試（按位置先後，每位先左後右），再上下盲試。不含原碼、不重複。
    /// sideOnly（2026-12-07，有重碼的短碼）：只試觸點那一側的鄰鍵，不盲試；按鍵記錄對不上就甚麼都不試
    static func cjTries(code: String, taps: [AdjTap]?, sideOnly: Bool = false) -> [CjTry] {
        let c = Array(code.lowercased())
        guard c.count >= cjMinLen, c.allSatisfy({ isLetter($0) }), !c.contains("z") else { return [] }
        var out: [CjTry] = [], seen = Set<String>()
        func add(_ i: Int, _ n: Character?, side: Bool, vertical: Bool = false) {
            guard let n, isLetter(n), n != "z", n != c[i] else { return }
            var x = c; x[i] = n
            let s = String(x)
            if seen.insert(s).inserted { out.append(CjTry(code: s, pos: i, side: side, vertical: vertical)) }
        }
        if let t = taps.flatMap({ alignedPrefix(code: code, taps: $0) }) {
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

    struct CjAdj: Equatable {
        let word: String
        let code: String
        let pos: Int
    }

    /// 倉頡鄰候選：鄰字（觸點側在前、各組內按字頻，不在字頻表的排後）→ 鄰詞（觸點側在前、碼表順序），去掉 exclude，不限個數。
    /// lookup(碼) = 碼表裏編碼正好是它的字詞（碼表順序）；rank(字) = 字頻名次（越小越常用），不是常用字 = nil
    static func cjPick(code: String, taps: [AdjTap]?, exclude: Set<String> = [], sideOnly: Bool = false,
                       lookup: (String) -> [String], rank: (String) -> Int?) -> [CjAdj] {
        let tries = cjTries(code: code, taps: taps, sideOnly: sideOnly)
        guard !tries.isEmpty else { return [] }
        var chars: [(a: CjAdj, group: Int, rank: Int, order: Int)] = []
        var words: [(a: CjAdj, group: Int, order: Int)] = []
        var n = 0
        for t in tries {
            for w in lookup(t.code) where !w.isEmpty && !exclude.contains(w) {
                n += 1
                if w.count == 1 {
                    // 2026-12-06（用户：ifamg 應出 ifamh 禓，只出了 無量）：不在常用字表的字也列，排在常用字之後（同組內）
                    chars.append((CjAdj(word: w, code: t.code, pos: t.pos), t.side ? 0 : (t.vertical ? 2 : 1), rank(w) ?? Int.max, n))
                } else {
                    words.append((CjAdj(word: w, code: t.code, pos: t.pos), t.side ? 0 : (t.vertical ? 2 : 1), n))
                }
            }
        }
        chars.sort { ($0.group, $0.rank, $0.order) < ($1.group, $1.rank, $1.order) }
        words.sort { ($0.group, $0.order) < ($1.group, $1.order) }
        var out: [CjAdj] = [], seen = Set<String>()
        for a in chars.map({ $0.a }) + words.map({ $0.a }) where seen.insert(a.word).inserted {
            out.append(a)
            if out.count >= cjMaxAdj { break }
        }
        return out
    }

    /// 五碼（滿碼）時這串碼有沒有單字：有 = 不矫正
    static func hasSingleChar(_ words: [String]) -> Bool { words.contains { $0.count == 1 } }
}

/// 念青倉頡：鄰字用的字頻名次（Keyboard/NqCharFreq.dat：UTF-8，一行一字，越前越常用；tools/cangjie/gen_charfreq.py 生成）
final class CjCharRank {
    static let shared = CjCharRank(path: Bundle.main.path(forResource: "NqCharFreq", ofType: "dat"))
    private var map: [String: Int] = [:]
    init(path: String?) {
        guard let p = path, let s = try? String(contentsOfFile: p, encoding: .utf8) else { return }
        var m = [String: Int](), i = 0
        s.enumerateLines { line, _ in
            let w = line.trimmingCharacters(in: .whitespaces)
            if !w.isEmpty, m[w] == nil { m[w] = i; i += 1 }
        }
        map = m
    }
    var ready: Bool { !map.isEmpty }
    func rank(_ w: String) -> Int? { map[w] }
}

/// 念青倉頡：導入的一號 / 二號詞庫按編碼精確查字詞（Core 的 nq_exact_* 用導入詞庫時一律 0，Core 不改，這裏在 Swift 層讀副本）。
/// 文件只在變了時重讀；按編碼排序的數組 + 二分查找（同碼保持文件先後）。
final class CjExactMap {
    private var codes: [String] = []
    private var words: [String] = []
    private var key = ""

    init() {}

    /// url = 當前用的導入詞庫副本（nil = 沒用導入詞庫，清空）；decode = 讀文本（ImportDict.decode）
    func load(_ url: URL?, decode: (Data) -> String?) {
        guard let u = url else { codes = []; words = []; key = ""; return }
        let m = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date
        let k = u.path + "@" + String(m?.timeIntervalSince1970 ?? 0)
        guard k != key else { return }
        key = k
        guard let d = try? Data(contentsOf: u), let t = decode(d) else { codes = []; words = []; return }
        load(text: t)
    }

    /// 文本：每行「編碼⇥詞」（[NQIMPORT] 頭行、# 開頭等不是這個格式的行跳過）
    func load(text t: String) {
        var rows: [(c: String, w: String, i: Int)] = []
        var i = 0
        t.enumerateLines { line, _ in
            guard let tab = line.firstIndex(of: "\t") else { return }
            let c = String(line[..<tab])
            let w = line[line.index(after: tab)...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !c.isEmpty, c.count <= 12, !w.isEmpty, c.unicodeScalars.allSatisfy({ $0.value >= 0x61 && $0.value <= 0x7A }) else { return }
            rows.append((c, w, i)); i += 1
        }
        rows.sort { $0.c != $1.c ? $0.c < $1.c : $0.i < $1.i }
        codes = rows.map { $0.c }
        words = rows.map { $0.w }
    }

    var isEmpty: Bool { codes.isEmpty }

    func words(_ code: String) -> [String] {
        var lo = 0, hi = codes.count
        while lo < hi { let m = (lo + hi) / 2; if codes[m] < code { lo = m + 1 } else { hi = m } }
        var out: [String] = []
        while lo < codes.count, codes[lo] == code, out.count < 16 { out.append(words[lo]); lo += 1 }
        return out
    }
}
