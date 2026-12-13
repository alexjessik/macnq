import Foundation

/// 念青倉頡（2026-11-26）：注音（大千鍵位）/ 粵拼 查詞——鍵盤 Swift 層，數據 mmap，不整份讀進內存。只用 Foundation（tools/test/phonetic 單獨編譯測試）。
///   注音：Keyboard/NqZhuyin.dat（tools/gen_zhuyin.py；NQZY2「鍵序\t詞\t分\n」按鍵序排序，按行二分查找）。
///         鍵序 = 每音節大千鍵 + 聲調鍵（一聲 ' '、二聲 '6'、三聲 '3'、四聲 '4'、輕聲 '7'）。
///         沒打聲調的音節：中間的試五個聲調（最多 125 種組合）；最後一個按前綴找（ㄋㄧ → 你 / 泥 / 你好 …）。不同鍵的候選按「分」合併排序。
///   粵拼：Keyboard/NqJyut.dat（tools/gen_jyutping.py；NQJY 版本 2 二進制，無調鍵 + 帶調音節碼，見 data/jyutping/README.md）。
///         字母按粵拼音節切分（最長優先、可回溯；最後一個音節可以只打一半）；聲調數字可有可無，全部音節都帶調才查帶調表。
/// 候選 = (詞, 用掉的輸入字符數, 是否用完整個輸入)，與 Engine.pinyinCands 同形，鍵盤沿用臨時拼音的上屏 / 部分上屏流程。
final class Phonetic {
    enum Mode { case zhuyin, jyut }
    static let zhuyin = Phonetic(resource: "NqZhuyin", mode: .zhuyin)
    static let jyut = Phonetic(resource: "NqJyut", mode: .jyut)

    let mode: Mode
    private var data: Data?
    private var a = 0..<0                                   // 注音 A 段
    private var ntk = 0                                     // 粵拼：無調鍵數
    private var oTl = 0, oToned = 0, oIds = 0, oTlids = 0, oText = 0, oKpool = 0

    private init(resource: String, mode: Mode) {
        self.mode = mode
        load(Bundle.main.path(forResource: resource, ofType: "dat"))
    }
    /// 單元測試用
    init(path: String, mode: Mode) { self.mode = mode; load(path) }

    var ready: Bool { data != nil }

    private func load(_ path: String?) {
        guard let p = path, let d = try? Data(contentsOf: URL(fileURLWithPath: p), options: .alwaysMapped), d.count > 64 else { return }
        if mode == .zhuyin {
            guard let nl = d.firstIndex(of: 0x0A) else { return }
            let head = String(decoding: d[d.startIndex..<nl], as: UTF8.self).split(separator: " ")
            guard head.count == 3, head[0] == "NQZY2", let la = Int(head[1]), nl + 1 + la == d.count else { return }
            let s = nl + 1 - d.startIndex
            a = s..<(s + la)
            data = d
        } else {
            let ok: Bool = d.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
                guard p[0] == 0x4E, p[1] == 0x51, p[2] == 0x4A, p[3] == 0x59, u32(p, 4) == 2 else { return false }
                ntk = u32(p, 12)
                oTl = u32(p, 28); oToned = u32(p, 32); oIds = u32(p, 36); oTlids = u32(p, 40)
                oText = u32(p, 44); oKpool = u32(p, 48)
                return oKpool <= p.count
            }
            if ok { data = d }
        }
    }

    typealias Cand = (word: String, used: Int, exact: Bool)

    /// 輸入（注音 = 大千鍵字符；粵拼 = 小寫字母 + 聲調數字）的候選
    func cands(_ input: String, cap: Int = 80) -> [Cand] {
        guard data != nil, !input.isEmpty else { return [] }
        return mode == .zhuyin ? zhuyinCands(input, cap: cap) : jyutCands(input, cap: cap)
    }

    /// 編碼欄顯示：注音轉成注音符號（一聲不標），粵拼按音節加空格
    func display(_ input: String) -> String {
        if mode == .zhuyin {
            return Self.zySyllables(input).map { s in
                String(s.keys.map { Self.zySymbol[$0] ?? $0 }) + (s.tone.flatMap { Self.zyToneMark[$0] } ?? "")
            }.joined(separator: " ")
        }
        return Self.jyutSegments(input).map { $0.text }.joined(separator: " ")
    }

    /// 回車 / 切英文時原樣上屏的文字：注音 = 注音符號（含聲調），粵拼 = 字母
    func raw(_ input: String) -> String {
        mode == .zhuyin ? String(input.compactMap { $0 == " " ? nil : (Self.zySymbol[$0] ?? Self.zyToneMark[$0].flatMap { $0.first } ?? $0) }) : input
    }

    // MARK: - 注音
    static let zyKeys = "1qaz2wsxedcrfv5tgbyhnujm8ik,9ol.0p;/-"
    static let zyBopo = Array("ㄅㄆㄇㄈㄉㄊㄋㄌㄍㄎㄏㄐㄑㄒㄓㄔㄕㄖㄗㄘㄙㄧㄨㄩㄚㄛㄜㄝㄞㄟㄠㄡㄢㄣㄤㄥㄦ")
    static let zySymbol: [Character: Character] = Dictionary(uniqueKeysWithValues: zip(zyKeys, zyBopo))
    static let zyToneMark: [Character: String] = [" ": "", "6": "ˊ", "3": "ˇ", "4": "ˋ", "7": "˙"]
    static let zyTones: [Character] = [" ", "6", "3", "4", "7"]
    private static let zyInitial = Set("1qaz2wsxedcrfv5tgbyhn"), zyMedial = Set("ujm"), zyFinal = Set("8ik,9ol.0p;/-")
    /// 這個字符是不是大千鍵盤上的注音鍵（含聲調鍵 3 4 6 7；空格另算）
    static func isZhuyinKey(_ c: Character) -> Bool { zySymbol[c] != nil || c == "3" || c == "4" || c == "6" || c == "7" }
    static func isZhuyinTone(_ c: Character) -> Bool { zyToneMark[c] != nil }

    /// 大千鍵序切成音節：[聲母][介音][韻母][聲調]；下一個鍵接不上就另起一個音節
    static func zySyllables(_ s: String) -> [(keys: String, tone: Character?)] {
        var out: [(keys: String, tone: Character?)] = []
        var cur = "", stage = 0
        func close(_ t: Character?) { if !cur.isEmpty || t != nil { out.append((cur, t)) }; cur = ""; stage = 0 }
        for c in s {
            if isZhuyinTone(c) {
                if cur.isEmpty, let l = out.last, l.tone == nil { out.removeLast(); cur = l.keys }
                if cur.isEmpty { continue }                     // 單獨的聲調鍵：不算
                close(c); continue
            }
            let st = zyInitial.contains(c) ? 1 : zyMedial.contains(c) ? 2 : zyFinal.contains(c) ? 3 : 0
            if st == 0 { continue }
            if !cur.isEmpty && st <= stage { close(nil) }
            cur.append(c); stage = st
        }
        if !cur.isEmpty { out.append((cur, nil)) }
        return out
    }

    private func zhuyinCands(_ input: String, cap: Int) -> [Cand] {
        let syl = Self.zySyllables(input)
        guard !syl.isEmpty else { return [] }
        var out: [Cand] = []
        var seen = Set<String>()
        var lens: [Int] = []                                       // 前 n 個音節用掉的輸入字符數
        var acc = 0
        for s in syl { acc += s.keys.count + (s.tone == nil ? 0 : 1); lens.append(acc) }
        let full = input.count
        for n in stride(from: syl.count, through: 1, by: -1) {
            let part = Array(syl[0..<n])
            let lastOpen = n == syl.count && part[n - 1].tone == nil
            // 前面（最後一個開放音節之外）每個沒聲調的音節試五個聲調
            var combos = [""]
            for (i, s) in part.enumerated() {
                if i == n - 1 && lastOpen { break }
                let ts = s.tone.map { [$0] } ?? Self.zyTones
                var next: [String] = []
                for c in combos { for t in ts { next.append(c + s.keys + String(t)); if next.count >= 125 { break } } }
                combos = next
            }
            var exact: [(String, Int)] = [], longer: [(String, Int)] = []
            for c in combos {
                if lastOpen {
                    let pre = c + part[n - 1].keys
                    scanPrefix(pre) { key, w, sc in
                        if key.count == pre.utf8.count + 1, let l = key.last, Self.zyToneMark[Character(UnicodeScalar(l))] != nil { exact.append((w, sc)) }
                        else { longer.append((w, sc + 15)) }   // 多打了音節 / 半個音節：排在後面
                    }
                } else {
                    scanExact(c) { w, sc in exact.append((w, sc)) }
                }
            }
            let used = n == syl.count ? full : lens[n - 1]
            let isFull = used == full
            for (w, _) in exact.sorted(by: { $0.1 < $1.1 }) where seen.insert(w).inserted { out.append((w, used, isFull)) }
            for (w, _) in longer.sorted(by: { $0.1 < $1.1 }).prefix(30) where seen.insert(w).inserted { out.append((w, used, isFull)) }
            if out.count >= cap { break }
        }
        return Array(out.prefix(cap))
    }

    private func scanExact(_ key: String, _ f: (String, Int) -> Void) {
        guard let d = data else { return }
        let k = Array(key.utf8)
        d.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            var pos = lowerBound(p, a, k)
            while pos < a.upperBound {
                let (kr, w, sc, next) = fields3(p, pos, a.upperBound)
                guard kr.count == k.count, starts(p, kr, k) else { break }
                f(w, sc); pos = next
            }
        }
    }

    /// 鍵序以 key 開頭的行（最多看 4000 行）
    private func scanPrefix(_ key: String, maxLines: Int = 4000, _ f: ([UInt8], String, Int) -> Void) {
        guard let d = data else { return }
        let k = Array(key.utf8)
        d.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            var pos = lowerBound(p, a, k), n = 0
            while pos < a.upperBound, n < maxLines {
                let (kr, w, sc, next) = fields3(p, pos, a.upperBound)
                guard kr.count >= k.count, starts(p, kr, k) else { break }
                f(Array(UnsafeRawBufferPointer(rebasing: p[kr])), w, sc); pos = next; n += 1
            }
        }
    }

    private func lineStart(_ p: UnsafeRawBufferPointer, _ i: Int, _ lo: Int) -> Int {
        var j = i
        while j > lo && p[j - 1] != 0x0A { j -= 1 }
        return j
    }
    /// 從行首起：鍵範圍、詞、分、下一行行首
    private func fields3(_ p: UnsafeRawBufferPointer, _ pos: Int, _ end: Int) -> (Range<Int>, String, Int, Int) {
        var t = pos
        while t < end && p[t] != 0x09 { t += 1 }
        var t2 = t + 1
        while t2 < end && p[t2] != 0x09 && p[t2] != 0x0A { t2 += 1 }
        var e = t2, sc = 0
        if e < end && p[e] == 0x09 { e += 1; while e < end && p[e] != 0x0A { sc = sc * 10 + Int(p[e]) - 48; e += 1 } }
        let w = t + 1 <= t2 ? String(decoding: UnsafeRawBufferPointer(rebasing: p[(t + 1)..<t2]), as: UTF8.self) : ""
        return (pos..<t, w, sc, min(end, e + 1))
    }
    private func keyOnly(_ p: UnsafeRawBufferPointer, _ pos: Int, _ end: Int) -> (Range<Int>, Int) {
        var t = pos
        while t < end && p[t] != 0x09 { t += 1 }
        var e = t
        while e < end && p[e] != 0x0A { e += 1 }
        return (pos..<t, min(end, e + 1))
    }
    private func starts(_ p: UnsafeRawBufferPointer, _ k: Range<Int>, _ key: [UInt8]) -> Bool {
        guard k.count >= key.count else { return false }
        for i in 0..<key.count where p[k.lowerBound + i] != key[i] { return false }
        return true
    }
    private func less(_ p: UnsafeRawBufferPointer, _ k: Range<Int>, _ key: [UInt8]) -> Bool {
        var i = 0
        while i < k.count && i < key.count {
            let x = p[k.lowerBound + i], y = key[i]
            if x != y { return x < y }
            i += 1
        }
        return k.count < key.count
    }
    private func lowerBound(_ p: UnsafeRawBufferPointer, _ r: Range<Int>, _ key: [UInt8]) -> Int {
        var lo = r.lowerBound, hi = r.upperBound
        while lo < hi {
            let ls = lineStart(p, (lo + hi) / 2, lo)
            let (k, next) = keyOnly(p, ls, r.upperBound)
            if less(p, k, key) { lo = next } else { hi = ls }
        }
        return lo
    }

    // MARK: - 粵拼
    private static let jpInitials = ["", "b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "ng", "h", "gw", "kw", "w", "z", "c", "s", "j"]
    private static let jpFinals = ["aa", "aai", "aau", "aam", "aan", "aang", "aap", "aat", "aak", "ai", "au", "am", "an", "ang", "ap", "at", "ak",
                                   "e", "ei", "eu", "em", "en", "eng", "ep", "et", "ek", "i", "iu", "im", "in", "ing", "ip", "it", "ik",
                                   "o", "oi", "ou", "on", "ong", "ot", "ok", "oe", "oeng", "oet", "oek", "eoi", "eon", "eot",
                                   "u", "ui", "un", "ung", "ut", "uk", "yu", "yun", "yut", "a"]
    /// 粵拼音節（聲母 × 韻母，略寬；查不到的組合自然沒有候選）＋ 鼻音音節 m ng hm hng
    static let jpSyllables: Set<String> = {
        var s: Set<String> = ["m", "ng", "hm", "hng"]
        for i in jpInitials { for f in jpFinals where !(i.isEmpty && f == "a") { s.insert(i + f) } }
        return s
    }()
    static let jpPrefixes: Set<String> = {
        var s = Set<String>()
        for y in jpSyllables { for n in 1...y.count { s.insert(String(y.prefix(n))) } }
        return s
    }()

    struct JSeg { var letters: String; var tone: Character?; var complete: Bool; var text: String { letters + (tone.map { String($0) } ?? "") } }

    /// 粵拼輸入切成音節。字母段按最長音節優先、回溯求整段切完；最後一段的最後一個音節可以只打一半（complete = false）。
    /// 切不動的地方停下（後面的字母不算進音節）。
    static func jyutSegments(_ input: String) -> [JSeg] {
        var runs: [(String, Character?)] = []
        var cur = ""
        for c in input {
            if c.isNumber {
                if !cur.isEmpty { runs.append((cur, c)); cur = "" }
                else if let l = runs.last, l.1 == nil { runs[runs.count - 1].1 = c }
            } else if c.isLetter { cur.append(c) }
        }
        if !cur.isEmpty { runs.append((cur, nil)) }
        var out: [JSeg] = []
        for (ri, run) in runs.enumerated() {
            let last = ri == runs.count - 1 && run.1 == nil
            let chars = Array(run.0)
            func dfs(_ i: Int) -> [String]? {
                if i == chars.count { return [] }
                for l in stride(from: min(6, chars.count - i), through: 1, by: -1) {
                    let s = String(chars[i..<(i + l)])
                    if jpSyllables.contains(s), let r = dfs(i + l) { return [s] + r }
                }
                if last, jpPrefixes.contains(String(chars[i...])) { return [String(chars[i...])] }
                return nil
            }
            if let parts = dfs(0) {
                for (k, s) in parts.enumerated() {
                    out.append(JSeg(letters: s, tone: k == parts.count - 1 ? run.1 : nil, complete: jpSyllables.contains(s) && !(last && k == parts.count - 1 && !jpSyllables.contains(s))))
                }
            } else {
                // 切不完：取能切的最長前綴，後面不算
                var i = 0
                while i < chars.count {
                    var got = false
                    for l in stride(from: min(6, chars.count - i), through: 1, by: -1) where jpSyllables.contains(String(chars[i..<(i + l)])) {
                        out.append(JSeg(letters: String(chars[i..<(i + l)]), tone: nil, complete: true)); i += l; got = true; break
                    }
                    if !got { return out }
                }
                return out
            }
        }
        return out
    }

    private func jyutCands(_ input: String, cap: Int) -> [Cand] {
        let seg = Self.jyutSegments(input)
        guard !seg.isEmpty else { return [] }
        // 每個音節在輸入裏用掉的字符數
        var lens: [Int] = []
        var acc = 0
        for s in seg { acc += s.text.count; lens.append(acc) }
        let full = input.count
        var out: [Cand] = []
        var seen = Set<String>()
        for n in stride(from: seg.count, through: 1, by: -1) {
            let part = Array(seg[0..<n])
            let used = lens[n - 1]
            let isFull = used == full
            let toned = part.allSatisfy { $0.tone != nil }
            let key = part.map { toned ? $0.text : $0.letters }.joined()
            let open = n == seg.count && (part[n - 1].tone == nil)
            var got = find(key, toned: toned)
            if open {   // 最後一個音節沒打聲調（或只打一半）：無調表按前綴補（先短後長）
                got += prefixWords(key, cap: 30)
            }
            for w in got where seen.insert(w).inserted { out.append((w, used, isFull)) }
            if out.count >= cap { break }
        }
        return Array(out.prefix(cap))
    }

    private func u32(_ p: UnsafeRawBufferPointer, _ o: Int) -> Int { Int(p.loadUnaligned(fromByteOffset: o, as: UInt32.self).littleEndian) }
    private func u16(_ p: UnsafeRawBufferPointer, _ o: Int) -> Int { Int(p.loadUnaligned(fromByteOffset: o, as: UInt16.self).littleEndian) }

    /// 第 i 個無調鍵：鍵在 kpool 的範圍（字母 a–z，遇到 < 'a' 的音節碼即止）、帶調鍵序號範圍、另存詞表範圍
    private func tlrec(_ p: UnsafeRawBufferPointer, _ i: Int) -> (key: Range<Int>, toned: Range<Int>, own: Range<Int>) {
        let o = oTl + 12 * i
        let ko = oKpool + u32(p, o)
        var e = ko
        while p[e] >= 0x61 { e += 1 }
        return (ko..<e, u32(p, o + 4)..<u32(p, o + 16), u32(p, o + 8)..<u32(p, o + 20))
    }
    /// 詞表 ids[r]：每項 = TEXT（UTF-16LE）碼元偏移 << 8 | 碼元數
    private func words(_ p: UnsafeRawBufferPointer, _ ids: Int, _ r: Range<Int>) -> [String] {
        return r.map { j -> String in
            let v = u32(p, ids + 4 * j)
            let o = oText + 2 * (v >> 8)
            let units = (0..<(v & 0xFF)).map { p.loadUnaligned(fromByteOffset: o + 2 * $0, as: UInt16.self).littleEndian }
            return String(decoding: units, as: UTF16.self)
        }
    }
    private func tonedWords(_ p: UnsafeRawBufferPointer, _ t: Int) -> [String] {
        return words(p, oIds, u32(p, oToned + 4 * t)..<u32(p, oToned + 4 * t + 4))
    }
    /// 無調鍵的詞表：有另存用另存，否則（只有一個帶調鍵）用該帶調鍵的
    private func tlWords(_ p: UnsafeRawBufferPointer, _ r: (key: Range<Int>, toned: Range<Int>, own: Range<Int>)) -> [String] {
        return r.own.isEmpty ? tonedWords(p, r.toned.lowerBound) : words(p, oTlids, r.own)
    }
    private func jLower(_ p: UnsafeRawBufferPointer, _ key: [UInt8]) -> Int {
        var lo = 0, hi = ntk
        while lo < hi {
            let mid = (lo + hi) / 2
            if less(p, tlrec(p, mid).key, key) { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// 整鍵查詞（帶調鍵如 hoeng1gong2 / 無調鍵如 hoenggong），按數據裏的先後
    private func find(_ key: String, toned: Bool) -> [String] {
        guard let d = data else { return [] }
        var letters: [UInt8] = [], code: [UInt8] = []
        var n = 0
        for b in key.utf8 {
            if b >= 0x61 && b <= 0x7A { letters.append(b); n += 1 }
            else if b >= 0x31 && b <= 0x36 { if n > 0 { code.append(UInt8(n * 8) + b - 0x30) }; n = 0 }
        }
        return d.withUnsafeBytes { (p: UnsafeRawBufferPointer) -> [String] in
            let i = jLower(p, letters)
            guard i < ntk else { return [] }
            let r = tlrec(p, i)
            guard r.key.count == letters.count, starts(p, r.key, letters) else { return [] }
            if !toned { return tlWords(p, r) }
            var c = r.key.upperBound                        // 各帶調鍵的音節碼（字母數×8＋聲調），以 0 結尾，按帶調鍵序
            for t in r.toned {
                var e = c
                while p[e] != 0 { e += 1 }
                if e - c == code.count, (0..<code.count).allSatisfy({ p[c + $0] == code[$0] }) { return tonedWords(p, t) }
                c = e + 1
            }
            return []
        }
    }

    /// 無調鍵以 key 開頭、比 key 長的鍵的詞（鍵短的先，每鍵取前 3 個），最多 cap 個
    private func prefixWords(_ key: String, cap: Int) -> [String] {
        guard let d = data else { return [] }
        let k = Array(key.utf8)
        return d.withUnsafeBytes { (p: UnsafeRawBufferPointer) -> [String] in
            var i = jLower(p, k)
            var hits: [(Int, Int)] = []                    // (鍵長, 無調鍵序號)
            var scanned = 0
            while i < ntk, scanned < 3000 {
                let r = tlrec(p, i)
                guard starts(p, r.key, k) else { break }
                if r.key.count > k.count { hits.append((r.key.count, i)) }
                i += 1; scanned += 1
            }
            var out: [String] = []
            for h in hits.sorted(by: { $0.0 < $1.0 }) {
                out += tlWords(p, tlrec(p, h.1)).prefix(3)
                if out.count >= cap { break }
            }
            return Array(out.prefix(cap))
        }
    }

    // MARK: - 九宮格（2026-11-28 批次 A）
    // 輸入序列（字符串，每個字符一個「鍵」）：
    //   '0'～'9' = 九宮格數字鍵（注音：傳統手機注音排法 1～9、0；粵拼：手機 T9 字母 2 abc … 9 wxyz）
    //   ①～⑥     = 聲調鍵（注音 ① 陰平 ② 陽平 ③ 上聲 ④ 去聲 ⑤ 輕聲；粵拼 ①～⑥ = 第 1～6 聲），只管緊挨在前面的那個音節
    //   小寫字母 = 粵拼划動選定的字母（只配這一個字母）
    // 不打聲調 = 不過濾聲調（注音：中間音節試五個聲調、最後一個按前綴；粵拼：查無調表）。
    // 切音節：注音按 聲母（1～6）→ 介音（7）→ 韻母（8 9 0）的次序（可回溯）；粵拼按音節表（可回溯，最後一個可只打一半）。
    // 每一步用數據的前綴是否存在剪枝，所以數字鍵展開的組合不會爆炸。

    /// 注音九宮格各鍵的注音符號（鍵上文字）
    static let zyT9Bopo: [Character: String] = ["1": "ㄅㄆㄇㄈ", "2": "ㄉㄊㄋㄌ", "3": "ㄍㄎㄏ", "4": "ㄐㄑㄒ", "5": "ㄓㄔㄕㄖ",
                                                "6": "ㄗㄘㄙ", "7": "ㄧㄨㄩ", "8": "ㄚㄛㄜㄝ", "9": "ㄞㄟㄠㄡ", "0": "ㄢㄣㄤㄥㄦ"]
    /// 同上，換成數據用的大千鍵字符
    static let zyT9Keys: [Character: [Character]] = {
        var m: [Character: [Character]] = [:]
        let back = Dictionary(uniqueKeysWithValues: zip(zyBopo, zyKeys))
        for (d, s) in zyT9Bopo { m[d] = s.compactMap { back[$0] } }
        return m
    }()
    /// 注音鍵的位置：聲母 1、介音 2、韻母 3
    private static func zyStage(_ d: Character) -> Int { d == "7" ? 2 : (d == "8" || d == "9" || d == "0") ? 3 : 1 }
    static let jpT9Letters: [Character: String] = ["2": "abc", "3": "def", "4": "ghi", "5": "jkl", "6": "mno", "7": "pqrs", "8": "tuv", "9": "wxyz"]
    private static let jpLetterDigit: [Character: Character] = {
        var m: [Character: Character] = [:]
        for (d, s) in jpT9Letters { for c in s { m[c] = d } }
        return m
    }()
    private static func jpDigits(_ s: String) -> String { String(s.compactMap { jpLetterDigit[$0] }) }
    /// 數字串 → 粵拼音節 / 只打一半的音節（不是完整音節的前綴）
    private static let jpT9Full: [String: [String]] = Dictionary(grouping: jpSyllables.sorted(), by: { jpDigits($0) })
    private static let jpT9Half: [String: [String]] = Dictionary(grouping: jpPrefixes.subtracting(jpSyllables).sorted(), by: { jpDigits($0) })

    static let t9ToneMarks: [Character] = ["①", "②", "③", "④", "⑤", "⑥"]
    static func t9Tone(_ c: Character) -> Int? { t9ToneMarks.firstIndex(of: c).map { $0 + 1 } }
    /// 聲調鍵循環的聲調數：注音 5（含輕聲）、粵拼 6
    var t9ToneCount: Int { mode == .zhuyin ? 5 : 6 }
    /// 注音聲調 1～5 → 數據裏的聲調鍵
    private static let zyToneKey: [Character] = [" ", "6", "3", "4", "7"]
    static let zyToneShown = ["ˉ", "ˊ", "ˇ", "ˋ", "˙"]
    /// 批次 B（2026-11-28）：長按聲調鍵彈出的選單，第 i 項 = 聲調 i + 1（注音 ˉ ˊ ˇ ˋ ˙、粵拼 1～6）
    static func t9ToneLabels(zhuyin: Bool) -> [String] { zhuyin ? zyToneShown : ["1", "2", "3", "4", "5", "6"] }
    /// 長按選單直接點選聲調 tone（1…count）：前一個音節已有聲調就換掉，沒有就加上；tone = 0 = 去掉聲調。
    /// 沒打字、或 tone 超出範圍時不變；加上後不超過 maxLen 個鍵（同聲調鍵循環的 24 鍵上限）
    static func t9SetTone(_ digits: String, tone: Int, count: Int, maxLen: Int = 24) -> String {
        guard let last = digits.last, tone >= 0, tone <= count, tone <= t9ToneMarks.count else { return digits }
        var s = digits
        if t9Tone(last) != nil { s.removeLast() }
        if tone > 0 {
            guard s.count < maxLen else { return digits }
            s.append(t9ToneMarks[tone - 1])
        }
        return s
    }

    struct T9Cand { var word: String; var used: Int; var exact: Bool; var syl: Int }
    /// cands = 候選；choices / choiceKeys = 左欄（下一個音節，顯示 / 內部寫法）；shown = 編碼條
    struct T9Result { var cands: [T9Cand] = []; var choices: [String] = []; var choiceKeys: [String] = []; var shown = "" }
    private struct T9Path { var syl: [String]; var tones: [Int?]; var used: Int; var key: String; var open: Bool }

    private func tokMatches(_ t: Character, _ c: Character) -> Bool {
        if mode == .zhuyin { return Self.zyT9Keys[t]?.contains(c) ?? false }
        if let g = Self.jpT9Letters[t] { return g.contains(c) }
        return t == c
    }

    /// 九宮格查詞。seq = 輸入序列（見上），pins = 左欄定下的前幾個音節（內部寫法：注音 = 大千鍵、粵拼 = 字母）
    func t9(_ seq: String, pins: [String] = [], cap: Int = 80) -> T9Result {
        let t = Array(seq)
        guard data != nil, !t.isEmpty else { return T9Result() }
        var paths: [T9Path] = []
        var budget = 6000
        if mode == .zhuyin { zyWalk(t, pins, 0, [], [], "", &paths, &budget) } else { jpWalk(t, pins, 0, [], [], "", &paths, &budget) }
        guard !paths.isEmpty else {
            var r = T9Result(); r.shown = t9Raw(pins, t, from: pins.reduce(0) { $0 + $1.count }); return r
        }
        // 每條路徑查詞：(分, 詞, 路徑序號)。分小的在前；多打 / 只打一半的排後
        var byUsed: [Int: [(Int, String, Int)]] = [:]
        for (pi, p) in paths.enumerated() {
            var got: [(Int, String)] = []
            if mode == .zhuyin {
                if p.open {
                    for tk in Self.zyToneKey { scanExact(p.key + String(tk)) { w, sc in got.append((sc, w)) } }
                    if p.used == t.count {
                        let need = p.key.utf8.count + 1
                        scanPrefix(p.key, maxLines: 1500) { key, w, sc in
                            if key.count > need { got.append((sc + 15, w)) }
                        }
                    }
                } else { scanExact(p.key) { w, sc in got.append((sc, w)) } }
            } else {
                let toned = p.tones.allSatisfy { $0 != nil }
                var ex = find(p.key, toned: toned)
                let free = p.tones.indices.filter { p.tones[$0] == nil }
                if !toned && free.count < p.tones.count && free.count <= 2 {
                    // 部分音節打了聲調：沒打的試 1～6 聲，只留讀音對得上的詞（順序仍按無調表）
                    var ok = Set<String>()
                    var combos: [[Int?]] = [p.tones]
                    for f in free { combos = combos.flatMap { c in (1...6).map { v -> [Int?] in var x = c; x[f] = v; return x } } }
                    for c in combos { ok.formUnion(find(jpKey(p.syl, c), toned: true)) }
                    ex = ex.filter { ok.contains($0) }
                }
                for (r, w) in ex.enumerated() { got.append((r * 4 - min(ex.count, 400) / 40, w)) }
                if p.open && p.used == t.count {
                    for (r, w) in prefixWords(p.key.filter { $0.isLetter }, cap: 20).enumerated() { got.append((200 + r, w)) }
                }
            }
            for (sc, w) in got { byUsed[p.used, default: []].append((sc, w, pi)) }
        }
        var r = T9Result()
        var seen = Set<String>()
        var firstPath: Int?
        var order: [Int] = []                         // 候選對應的路徑（左欄排序用）
        for used in byUsed.keys.sorted(by: >) {
            for (_, w, pi) in byUsed[used]!.sorted(by: { $0.0 != $1.0 ? $0.0 < $1.0 : $0.2 < $1.2 }) where seen.insert(w).inserted {
                r.cands.append(T9Cand(word: w, used: used, exact: used == t.count, syl: paths[pi].syl.count))
                order.append(pi)
                if firstPath == nil { firstPath = pi }
                if r.cands.count >= cap { break }
            }
            if r.cands.count >= cap { break }
        }
        // 左欄：下一個（沒定下的）音節，按候選先後，再補其餘路徑
        var cs = Set<String>()
        for pi in order + Array(paths.indices) {
            let p = paths[pi]
            guard p.syl.count > pins.count else { continue }
            let s = p.syl[pins.count]
            if cs.insert(s).inserted { r.choiceKeys.append(s); r.choices.append(sylShown(s, nil)) }
            if r.choiceKeys.count >= 40 { break }
        }
        if let fp = firstPath ?? paths.indices.first {
            let p = paths[fp]
            var parts: [String] = []
            var pos = 0
            for s in p.syl {
                pos += s.count
                var tone: Int? = nil
                if pos < t.count, let tn = Self.t9Tone(t[pos]) { tone = tn; pos += 1 }
                parts.append(sylShown(s, tone))
            }
            r.shown = parts.joined(separator: " ")
            if p.used < t.count { r.shown += " " + t[p.used...].map { Self.t9Tone($0).map { String($0) } ?? String($0) }.joined() }
        }
        return r
    }

    /// 編碼條上的一個音節：注音符號 + 聲調記號 / 粵拼字母 + 聲調數字
    private func sylShown(_ s: String, _ tone: Int?) -> String {
        if mode == .zhuyin { return String(s.map { Self.zySymbol[$0] ?? $0 }) + (tone.map { Self.zyToneShown[$0 - 1] } ?? "") }
        return s + (tone.map { String($0) } ?? "")
    }
    private func t9Raw(_ pins: [String], _ t: [Character], from: Int) -> String {
        let a = pins.map { sylShown($0, nil) }.joined(separator: " ")
        let rest = t.count > from ? String(t[from...].map { Self.t9Tone($0).map { Character(String($0)) } ?? $0 }) : ""
        return [a, rest].filter { !$0.isEmpty }.joined(separator: " ")
    }
    /// 回車原樣上屏：注音 = 注音符號（含聲調記號），粵拼 = 字母 + 聲調數字（不留空格）
    func t9Plain(_ shown: String) -> String { shown.replacingOccurrences(of: " ", with: "") }

    private func zhuyinHasPrefix(_ key: String) -> Bool {
        guard let d = data else { return false }
        let k = Array(key.utf8)
        return d.withUnsafeBytes { (p: UnsafeRawBufferPointer) -> Bool in
            let pos = lowerBound(p, a, k)
            guard pos < a.upperBound else { return false }
            return starts(p, keyOnly(p, pos, a.upperBound).0, k)
        }
    }
    private func jyutHasPrefix(_ letters: String) -> Bool {
        guard let d = data else { return false }
        let k = Array(letters.utf8)
        return d.withUnsafeBytes { (p: UnsafeRawBufferPointer) -> Bool in
            let i = jLower(p, k)
            return i < ntk && starts(p, tlrec(p, i).key, k)
        }
    }

    private func zyWalk(_ t: [Character], _ pins: [String], _ i: Int, _ syl: [String], _ tones: [Int?], _ key: String,
                        _ out: inout [T9Path], _ budget: inout Int) {
        guard i < t.count, budget > 0 else { return }
        var stage = 0
        var len = 0
        var expand: [String] = [""]
        while i + len < t.count, len < 3 {
            let d = t[i + len]
            guard let g = Self.zyT9Keys[d] else { break }            // 聲調鍵 / 別的：音節到此為止
            let st = Self.zyStage(d)
            guard st > stage else { break }
            stage = st; len += 1
            expand = expand.flatMap { e in g.map { e + String($0) } }
            let j = i + len
            for s in expand {
                budget -= 1
                if budget <= 0 { return }
                if syl.count < pins.count && s != pins[syl.count] { continue }
                if j < t.count, let tn = Self.t9Tone(t[j]), tn <= 5 {
                    let k2 = key + s + String(Self.zyToneKey[tn - 1])
                    guard zhuyinHasPrefix(k2) else { continue }
                    out.append(T9Path(syl: syl + [s], tones: tones + [tn], used: j + 1, key: k2, open: false))
                    zyWalk(t, pins, j + 1, syl + [s], tones + [tn], k2, &out, &budget)
                } else if j == t.count {
                    guard zhuyinHasPrefix(key + s) else { continue }
                    out.append(T9Path(syl: syl + [s], tones: tones + [nil], used: j, key: key + s, open: true))
                } else {
                    guard zhuyinHasPrefix(key + s) else { continue }
                    for tk in Self.zyToneKey {
                        let k2 = key + s + String(tk)
                        guard zhuyinHasPrefix(k2) else { continue }
                        out.append(T9Path(syl: syl + [s], tones: tones + [nil], used: j, key: k2, open: false))
                        zyWalk(t, pins, j, syl + [s], tones + [nil], k2, &out, &budget)
                    }
                }
            }
        }
    }

    private func jpWalk(_ t: [Character], _ pins: [String], _ i: Int, _ syl: [String], _ tones: [Int?], _ letters: String,
                        _ out: inout [T9Path], _ budget: inout Int) {
        guard i < t.count, budget > 0 else { return }
        var run = 0                                                   // 到下一個聲調鍵為止有幾個字母鍵
        while i + run < t.count, Self.t9Tone(t[i + run]) == nil { run += 1 }
        guard run > 0 else { return }
        let digits = String(t[i..<(i + run)].map { c -> Character in Self.jpLetterDigit[c] ?? c })
        for len in stride(from: min(6, run), through: 1, by: -1) {
            let dk = String(digits.prefix(len))
            let j = i + len
            let atEnd = j == t.count
            var opts = (Self.jpT9Full[dk] ?? []).map { ($0, true) }
            if atEnd { opts += (Self.jpT9Half[dk] ?? []).map { ($0, false) } }
            for (s, complete) in opts {
                budget -= 1
                if budget <= 0 { return }
                if syl.count < pins.count && s != pins[syl.count] { continue }
                guard zip(t[i..<j], s).allSatisfy({ tokMatches($0, $1) }) else { continue }
                let l2 = letters + s
                guard jyutHasPrefix(l2) else { continue }
                if j < t.count, let tn = Self.t9Tone(t[j]) {
                    guard complete, tn <= 6 else { continue }
                    let tl = tones + [tn]
                    out.append(T9Path(syl: syl + [s], tones: tl, used: j + 1, key: jpKey(syl + [s], tl), open: false))
                    jpWalk(t, pins, j + 1, syl + [s], tl, l2, &out, &budget)
                } else {
                    let tl = tones + [nil]
                    out.append(T9Path(syl: syl + [s], tones: tl, used: j, key: jpKey(syl + [s], tl), open: atEnd))
                    if complete && !atEnd { jpWalk(t, pins, j, syl + [s], tl, l2, &out, &budget) }
                }
            }
        }
    }
    /// 粵拼查詞鍵：全部音節都帶調 → hoeng1gong2，否則只要字母
    private func jpKey(_ syl: [String], _ tones: [Int?]) -> String {
        if tones.allSatisfy({ $0 != nil }) { return zip(syl, tones).map { $0 + String($1!) }.joined() }
        return syl.joined()
    }
}
