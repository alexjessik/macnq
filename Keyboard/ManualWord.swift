import Foundation

/// 2026-12-11（用户定）：键盘里「加词」的纯逻辑——编码怎么取、读音怎么换、输入怎么清理（只用 Foundation，单元测试 tools/test/manualword）。
/// 引擎那边是 Core/nqpy.c 的 nqpy_manual_*：打的按键正好等于编码时这个词排第一；有读音的同时进用户词（不被挤掉）。
enum ManualWord {
    /// 有读音的词最多几个字（= 引擎一个词最多 8 个音节；词最多 24 个 UTF-16）
    static let maxSyllables = 8
    static let maxWordUTF16WithReading = 24
    /// 没读音的（英文、符号、长句）只按编码出：最多 32 个 UTF-16
    static let maxWordUTF16 = 32
    static let maxCodeLength = 31

    enum CodeKind: Int { case full = 0, initials = 1, custom = 2 }

    /// 输入框里打 / 粘贴的词：去掉前后空白和换行，换行当空格去掉；太长截掉
    static func cleanWord(_ s: String) -> String {
        let one = s.components(separatedBy: .newlines).joined()
        let t = one.trimmingCharacters(in: .whitespacesAndNewlines)
        var out = ""
        for ch in t {
            if (out + String(ch)).utf16.count > maxWordUTF16 { break }
            out.append(ch)
        }
        return out
    }

    /// 编码：只认 a-z（大写当小写，空格和 ' 去掉），1～31 个；不合格 = nil
    static func cleanCode(_ s: String) -> String? {
        var out = ""
        for ch in s.lowercased() {
            if ch == " " || ch == "'" { continue }
            guard let a = ch.asciiValue, a >= 97, a <= 122 else { return nil }
            out.append(ch)
        }
        return (1...maxCodeLength).contains(out.count) ? out : nil
    }

    /// "zhang san" → ["zhang", "san"]
    static func syllables(_ py: String) -> [String] { py.split(separator: " ").map(String.init) }
    /// 全拼编码：zhangsan
    static func fullCode(_ syl: [String]) -> String { syl.joined() }
    /// 首字母编码：zs（zh / ch / sh 也只取第一个字母，同简拼 zs）
    static func initialsCode(_ syl: [String]) -> String { String(syl.compactMap { $0.first }) }

    /// 按选的方式取编码；自定的用 custom
    static func code(kind: CodeKind, syl: [String], custom: String) -> String {
        switch kind {
        case .full: return fullCode(syl)
        case .initials: return initialsCode(syl)
        case .custom: return custom
        }
    }

    /// 这个词能不能带读音（字数 = 音节数，1～8 个，24 个 UTF-16 以内）
    static func canHaveReading(word: String, syl: [String]) -> Bool {
        !syl.isEmpty && syl.count <= maxSyllables && word.count == syl.count && word.utf16.count <= maxWordUTF16WithReading
    }

    /// 多音字换下一个读音（轮着换）；options 空 = 不变
    static func nextReading(_ current: String, options: [String]) -> String {
        guard !options.isEmpty else { return current }
        if let i = options.firstIndex(of: current) { return options[(i + 1) % options.count] }
        return options[0]
    }
}
