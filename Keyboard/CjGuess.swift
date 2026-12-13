import Foundation

/// 念青倉頡（2026-11-26）：倉頡 / 速成的猜詞與猜詞聯想（鍵盤 Swift 層；Core 的猜詞只在 maxCodes == 4 時生效，Core 不改）。
/// 數據 Keyboard/NqCjGuess.dat（tools/cangjie/gen_cjguess.py 生成，mmap，不整份讀進內存）：
///   A 段「碼\t詞\n」按碼排序（滿碼猜詞），B 段「詞\t名次\n」按詞排序（以上屏字開頭的詞，聯想用）。
/// 導入詞庫裏有的詞不當猜詞（導入文件只在變了時讀一次，存詞的哈希）。
final class CjGuess {
    static let shared = CjGuess(resource: "NqCjGuess")
    /// 共用詞庫聯想（只 B 段，data/words/詞庫.txt；注音 / 粵拼上屏後用——倉頡的詞庫聯想在 Core 碼表裏）
    static let words = CjGuess(resource: "NqWordAssoc")
    static let cj3 = CjGuess(resource: "NqCj3Guess")     // 倉頡三代：同一猜詞詞庫，三代碼
    /// 按碼表取（倉頡三代用 NqCj3Guess，其餘用 NqCjGuess）
    static func of(_ edition: Int) -> CjGuess { edition == 83 ? cj3 : shared }   // 83 = NqEdition.cj3（不引用，單元測試只編本文件）
    private var data: Data?
    private var a = 0..<0, b = 0..<0
    private var skip = Set<Int>()
    private var skipKey = ""

    private init(resource: String) { load(Bundle.main.path(forResource: resource, ofType: "dat")) }
    /// 單元測試用（tools/test/cjguess）
    init(path: String) { load(path) }

    private func load(_ path: String?) {
        guard let p = path,
              let d = try? Data(contentsOf: URL(fileURLWithPath: p), options: .alwaysMapped),
              let nl = d.firstIndex(of: 0x0A) else { return }
        let head = String(decoding: d[d.startIndex..<nl], as: UTF8.self).split(separator: " ")
        guard head.count == 3, head[0] == "NQCJG1", let la = Int(head[1]), let lb = Int(head[2]),
              nl + 1 + la + lb <= d.count else { return }
        let s = nl + 1 - d.startIndex
        a = s..<(s + la); b = (s + la)..<(s + la + lb)
        data = d
    }

    var ready: Bool { data != nil }

    /// 導入詞庫（鍵盤資料夾裏的副本）的詞：只在文件變了時重讀
    func setImports(_ urls: [URL], decode: (Data) -> String?) {
        let key = urls.map { u in
            let m = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date
            return u.lastPathComponent + "@" + String(m?.timeIntervalSince1970 ?? 0)
        }.joined(separator: "|")
        guard key != skipKey else { return }
        skipKey = key
        var s = Set<Int>()
        for u in urls {
            guard let d = try? Data(contentsOf: u), let t = decode(d) else { continue }
            t.enumerateLines { line, _ in
                guard let tab = line.firstIndex(of: "\t") else { return }
                let w = line[line.index(after: tab)...].trimmingCharacters(in: .whitespacesAndNewlines)
                if w.count >= 2 { s.insert(w.hashValue) }
            }
        }
        skip = s
    }

    /// 滿碼 code 的猜詞（按頻率先後），最多 cap 個，去掉導入詞庫有的詞
    func words(_ code: String, cap: Int = 10) -> [String] {
        guard let d = data, !code.isEmpty else { return [] }
        let key = Array(code.utf8)
        var out: [String] = []
        d.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            var pos = lowerBound(p, a, key)
            while pos < a.upperBound, out.count < cap {
                let (k, v, next) = fields(p, pos, a.upperBound)
                guard equal(p, k, key) else { break }
                let w = String(decoding: UnsafeRawBufferPointer(rebasing: p[v]), as: UTF8.self)
                if !skip.contains(w.hashValue) { out.append(w) }
                pos = next
            }
        }
        return out
    }

    /// 以 head 開頭、比 head 長的猜詞庫詞（按頻率先後），最多 cap 個
    func prefixWords(_ head: String, cap: Int = 30) -> [String] {
        guard let d = data, !head.isEmpty else { return [] }
        let key = Array(head.utf8)
        var got: [(w: String, r: Int)] = []
        d.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            var pos = lowerBound(p, b, key)
            var n = 0
            while pos < b.upperBound, n < 400 {
                let (k, v, next) = fields(p, pos, b.upperBound)
                guard k.count >= key.count, equal(p, k.lowerBound..<(k.lowerBound + key.count), key) else { break }
                if k.count > key.count {
                    let w = String(decoding: UnsafeRawBufferPointer(rebasing: p[k]), as: UTF8.self)
                    let r = Int(String(decoding: UnsafeRawBufferPointer(rebasing: p[v]), as: UTF8.self)) ?? Int.max
                    if !skip.contains(w.hashValue) { got.append((w, r)) }
                }
                n += 1
                pos = next
            }
        }
        return got.sorted { $0.r < $1.r }.prefix(cap).map { $0.w }
    }

    // MARK: 行內二分查找（行 = 鍵\t值\n）
    private func lineStart(_ p: UnsafeRawBufferPointer, _ i: Int, _ lo: Int) -> Int {
        var j = i
        while j > lo && p[j - 1] != 0x0A { j -= 1 }
        return j
    }
    /// 從行首 pos 起：鍵、值的字節範圍，下一行行首
    private func fields(_ p: UnsafeRawBufferPointer, _ pos: Int, _ end: Int) -> (Range<Int>, Range<Int>, Int) {
        var t = pos
        while t < end && p[t] != 0x09 && p[t] != 0x0A { t += 1 }
        var e = t
        while e < end && p[e] != 0x0A { e += 1 }
        let v = t < e ? (t + 1)..<e : e..<e
        return (pos..<t, v, min(end, e + 1))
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
    private func equal(_ p: UnsafeRawBufferPointer, _ k: Range<Int>, _ key: [UInt8]) -> Bool {
        guard k.count == key.count else { return false }
        for i in 0..<key.count where p[k.lowerBound + i] != key[i] { return false }
        return true
    }
    /// 第一個鍵 ≥ key 的行首
    private func lowerBound(_ p: UnsafeRawBufferPointer, _ r: Range<Int>, _ key: [UInt8]) -> Int {
        var lo = r.lowerBound, hi = r.upperBound
        while lo < hi {
            let ls = lineStart(p, (lo + hi) / 2, lo)
            let (k, _, next) = fields(p, ls, r.upperBound)
            if less(p, k, key) { lo = next } else { hi = ls }
        }
        return lo
    }
}
