import Foundation

/// 念青倉頡（2026-11-26）：打繁出簡（繁 → 簡）。數據 Keyboard/NqT2S.dat 由 OpenCC TSCharacters + TSPhrases（Apache-2.0）生成
/// （tools/cangjie/gen_t2s.py）；mmap，按「最長匹配、詞優先」逐段查。只用 Foundation（不在 Core 裏；Core 的 s2t 不動）。
final class NqT2S {
    static let shared = NqT2S()
    /// 2026-12-03「轉為繁體」：同一格式的簡→繁表 NqS2T.dat（OpenCC STCharacters + STPhrases，tools/cangjie/gen_t2s.py s2t）
    static let s2t = NqT2S(path: Bundle.main.path(forResource: "NqS2T", ofType: "dat") ?? "")
    private var data: Data?
    private var body = 0..<0
    private var maxLen = 1

    private init() { load(Bundle.main.path(forResource: "NqT2S", ofType: "dat")) }
    /// 單元測試用（tools/test/t2s）
    init(path: String) { load(path) }

    private func load(_ path: String?) {
        guard let p = path, let d = try? Data(contentsOf: URL(fileURLWithPath: p), options: .alwaysMapped),
              let nl = d.firstIndex(of: 0x0A) else { return }
        let head = String(decoding: d[d.startIndex..<nl], as: UTF8.self).split(separator: " ")
        guard head.count == 2, head[0] == "NQT2S1", let m = Int(head[1]) else { return }
        maxLen = max(1, min(16, m))
        body = (nl + 1 - d.startIndex)..<d.count
        data = d
    }

    var ready: Bool { data != nil }

    /// 繁 → 簡；沒有數據時原樣返回
    func convert(_ s: String) -> String {
        guard let d = data, !s.isEmpty else { return s }
        let cs = Array(s)
        var out = ""
        out.reserveCapacity(s.utf8.count)
        d.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            var i = 0
            while i < cs.count {
                // 非漢字（ASCII、標點）直接照抄
                if let u = cs[i].unicodeScalars.first, u.value < 0x2E80 { out.append(cs[i]); i += 1; continue }
                var hit = false
                var n = min(maxLen, cs.count - i)
                while n >= 1 {
                    let key = Array(String(cs[i..<(i + n)]).utf8)
                    if let v = lookup(p, key) { out += v; i += n; hit = true; break }
                    n -= 1
                }
                if !hit { out.append(cs[i]); i += 1 }
            }
        }
        return out
    }

    private func lookup(_ p: UnsafeRawBufferPointer, _ key: [UInt8]) -> String? {
        var lo = body.lowerBound, hi = body.upperBound
        while lo < hi {
            var ls = (lo + hi) / 2
            while ls > lo && p[ls - 1] != 0x0A { ls -= 1 }
            var t = ls
            while t < body.upperBound && p[t] != 0x09 && p[t] != 0x0A { t += 1 }
            var e = t
            while e < body.upperBound && p[e] != 0x0A { e += 1 }
            // 比較 p[ls..<t] 與 key
            var c = 0, j = 0
            while j < key.count && ls + j < t {
                let x = p[ls + j], y = key[j]
                if x != y { c = x < y ? -1 : 1; break }
                j += 1
            }
            if c == 0 { c = (t - ls) < key.count ? -1 : ((t - ls) > key.count ? 1 : 0) }
            if c == 0 { return t < e ? String(decoding: UnsafeRawBufferPointer(rebasing: p[(t + 1)..<e]), as: UTF8.self) : nil }
            if c < 0 { lo = min(body.upperBound, e + 1) } else { hi = ls }
        }
        return nil
    }
}
