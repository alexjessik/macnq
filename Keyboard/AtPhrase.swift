import Foundation

/// 2026-12-10（用户）：@键短语——设置里最多 5 个邮箱（有先后），存在 App Group（NqPrefs.atEmails）。只用 Foundation（单元测试 tools/test/atphrase）。
///  · 2026-12-13（用户 12:23）所有 @ 键长按都弹同一排（barChoices）：中文候选栏 @、英文候选栏右二（简 / 繁位）的 @、符号页（中 / 英标点页第二排、
///    iPad 数字页）的 @、符号面板的 @ / ＠ 格——已设的邮箱在前（1 个也弹），全角＠、半角@ 放最后；没设邮箱时只弹 ＠ @；默认选中第一格，跟手选、松手上屏，
///    原样上屏不记录（各键盘的 outputRaw）。
///  · 用户 22:10 定、12:23 重申：长按一排里只是含有 @ 的键（「，。」「？」、英文「.」、数字页「%」、字母 S 等）一律不动。
enum AtPhrase {
    static let maxCount = 5

    /// 去掉首尾空白、空的、重复的（留第一个），最多 5 个，顺序不变
    static func normalize(_ list: [String]) -> [String] {
        var out: [String] = []
        for raw in list {
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty, !out.contains(s) else { continue }
            out.append(s)
            if out.count == maxCount { break }
        }
        return out
    }

    /// 2026-12-13（用户）：所有 @ 键长按的一排——已设的邮箱在前（哪怕只有 1 个也弹），全角＠、半角@ 按符页 @ 键原来的顺序放最后；
    /// 没设邮箱时只有 ＠ @。默认选中第一格。
    static let barTail = ["\u{FF20}", "\u{40}"]
    static func barChoices(_ phrases: [String]) -> [String] {
        normalize(phrases).filter { !barTail.contains($0) } + barTail
    }

    struct Decoration: Equatable {
        var alts: [String]
        var altDefault: Int
        var longText: String?
        var wide: Set<Int>      // alts 里哪几格是短语（选择条按文字量定宽）
    }

    /// 一个键要怎么改：char = 点按输出的字（.char 的值，没有 = nil），alts = 原来的长按一排。返回 nil = 不改。
    /// 2026-12-13（用户 12:23）：单独的 @ 键（点按出 @ 或 ＠）不论原来有没有长按选项、设没设邮箱，长按一律换成 barChoices（同候选栏 @），
    /// 默认第一格、不直接上屏（longText 不再用）；其他键（含长按一排里带 @ 的）不改。
    static func decorate(char: String?, alts: [String], altDefault: Int, isLetter: Bool, phrases: [String]) -> Decoration? {
        guard !isLetter, let c = char, c == "\u{40}" || c == "\u{FF20}" else { return nil }
        let ch = barChoices(phrases)
        return Decoration(alts: ch, altDefault: 0, longText: nil, wide: Set(0..<(ch.count - barTail.count)))
    }

    /// 符号面板的格子：@ / ＠ 两格长按弹 barChoices
    static func isAtCell(_ s: String) -> Bool { s == "\u{40}" || s == "\u{FF20}" }
}
