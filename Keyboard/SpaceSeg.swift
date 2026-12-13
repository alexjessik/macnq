import Foundation

/// 2026-12-06（用户）：空格上屏的子開關「整句切分」。連打的字母串按 DP 重新切分（不是貪心），每打一碼重切一次。
/// 規則（電腦上 20 句常用句測過 18 句整句對，原型 /tmp/seg/seg.c，PEN=0 P1=0 WC=300000）：
/// - 每段 1～5 碼、必須是碼表裏的完整編碼；段的成本 = 該碼最便宜的候選：
///   單字 = ln(字頻名次 + 20)（名次從 1 起；不在字頻表 = 30000），詞 = ln(300000)（幾乎只在沒有單字時才用）；
///   候選排第 i 位另加 0.15 × i。整句成本最小的切法勝出，段數不另罰。
/// - 最後一段可以是還沒打完的碼：由調用方把候選的末段交給引擎試，引擎有候選才算（見 KeyboardViewController.segChar）。
/// 純函數，不碰引擎，方便單元測試。
enum SpaceSeg {
    struct Piece { let code: String; let word: String; let cost: Double }

    static let maxSeg = 5
    static let maxRaw = 40
    static let unranked = 30000
    static let wordCost = log(300000.0)
    static let posCost = 0.15
    /// 末段不是完整碼（打到一半）時的成本：比不常用字還貴一點，免得整句打完時讓半截碼壓過完整碼
    static let partialCost = log(Double(unranked) + 20) + 1

    /// 一段編碼的最佳候選（nil = 不是完整碼）
    static func best(_ words: [String], rank: (String) -> Int?) -> (word: String, cost: Double)? {
        var bw: String?, bc = Double.infinity
        for (i, w) in words.prefix(20).enumerated() {
            let c: Double
            if w.count == 1 { c = log(Double((rank(w).map { $0 + 1 }) ?? unranked) + 20) }
            else { c = wordCost }
            let t = c + posCost * Double(i)
            if t < bc { bc = t; bw = w }
        }
        return bw.map { ($0, bc) }
    }

    /// raw[0..<j] 全部切成完整碼的最優解：返回每個 j（0...n）的 (成本, 切法)；切不出的 j 為 nil
    static func prefixes(_ raw: [Character], lookup: (String) -> (word: String, cost: Double)?) -> [(cost: Double, pieces: [Piece])?] {
        let n = raw.count
        var dp: [(cost: Double, pieces: [Piece])?] = Array(repeating: nil, count: n + 1)
        dp[0] = (0, [])
        if n == 0 { return dp }
        for i in 1...n {
            for l in 1...min(maxSeg, i) {
                guard let prev = dp[i - l] else { continue }
                let code = String(raw[(i - l)..<i])
                guard let b = lookup(code) else { continue }
                let c = prev.cost + b.cost
                if dp[i] == nil || c < dp[i]!.cost {
                    dp[i] = (c, prev.pieces + [Piece(code: code, word: b.word, cost: b.cost)])
                }
            }
        }
        return dp
    }

    /// 候選的「前面切好 + 末段」組合，按成本從低到高：末段 1～5 碼。末段是完整碼時用它的成本，否則 partialCost
    /// （末段能不能打要調用方問引擎）。
    static func plans(_ raw: String, lookup: (String) -> (word: String, cost: Double)?) -> [(head: [Piece], tail: String, cost: Double)] {
        let cs = Array(raw)
        let n = cs.count
        guard n > 0, n <= maxRaw else { return [] }
        let dp = prefixes(cs, lookup: lookup)
        var out: [(head: [Piece], tail: String, cost: Double)] = []
        for l in 1...min(maxSeg, n) {
            guard let h = dp[n - l] else { continue }
            let tail = String(cs[(n - l)..<n])
            let tc = lookup(tail)?.cost ?? partialCost
            out.append((h.pieces, tail, h.cost + tc))
        }
        return out.sorted { $0.cost < $1.cost }
    }
}
