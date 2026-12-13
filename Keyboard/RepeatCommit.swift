import Foundation

/// 2026-12-11（用户）：z键重复上屏（同 Windows 3.2.5）。只用 Foundation（单元测试 tools/test/zrep）。
///  · 没在打编码时只打一个 z：候选第 1 个 = 最近上屏的一条，第 2 个起 = 原来单打 z 的万能键候选（不变）；
///    空格 / 点第 1 个 = 再上屏一次；不选、接着打字母 = 照旧万能键查询，zz 照旧进临时拼音。还没有记录 = 和原来完全一样。
///  · 一条 = 一次上屏的文字（字词、英文单词、计算结果、快捷符号、表情……）+ 紧接着打的标点（「好的，」）；
///    英文一个字母一个字母上屏的，连着的字母算一条；打数字、空格、回车 = 这一条结束（数字 / 空白本身不记）。
///  · 重复上屏的那次不再记（z + 空格 一直重复同一条），紧接着的标点也不接到这一条上。
///  · 只在内存里（不存盘），键盘收起时清掉；无痕时不记、不显示（见 KeyboardViewController）。
struct RepeatCommit {
    enum Kind: Equatable { case text, letters, punct, digit, separator }

    private(set) var last: String? = nil      // 已经结束的上一条
    private var building: String? = nil       // 正在接标点的这一条
    private var buildingLetters = false       // 这一条是一个字母一个字母上屏的英文（还在接字母）
    private var afterRepeat = false           // 刚重复上屏过：接着的标点不记

    /// z 候选第 1 个要显示的（没有 = nil）
    var current: String? {
        let c = building ?? last
        return (c?.isEmpty ?? true) ? nil : c
    }

    /// 2026-12-11：单打 z、候选第 1 个是最近上屏的一条时，这一键先再上屏这一条（重复上屏，不记）——
    ///  · 空格（用户 22:01）：只上屏这一条；
    ///  · 「，。」键（用户 21:29）：上屏这一条，再出标点。
    ///  · 数字键、「、」等其他标点 / 符号键（用户 22:17「一起上重复」，KeyboardViewController.finishComposition）：上屏这一条，再出数字 / 标点。
    ///  · 长按回车（只换行，用户 23:19）：上屏这一条，再换行（\n / \r 不记，这一条照常结束）。
    ///  · 回车维持原样（回车英文上屏 = 上 z）。
    /// 不是这样时空格 / 标点交给引擎 = 上屏万能键第一个候选（总是「工」）。没有记录 / 不是单个 z / 第 1 个不是这一条 = 照旧。
    /// enabled = 设置开关「z键重复上屏」（zRepeat，默认关，用户 22:17）；关着 = 完全照旧
    static func keyTakesRepeat(enabled: Bool, chinese: Bool, engineSource: Bool, composing: Bool, code: String,
                                 firstIsRepeat: Bool, current: String?) -> Bool {
        enabled && chinese && engineSource && composing && code.lowercased() == "z" && firstIsRepeat && current != nil
    }

    mutating func clear() { last = nil; building = nil; buildingLetters = false; afterRepeat = false }

    /// 上屏的文字算哪一类（没指定时按内容猜）
    static func kind(of s: String) -> Kind {
        if s.isEmpty || s.allSatisfy({ $0.isWhitespace || $0.isNewline }) { return .separator }
        if s.allSatisfy({ $0.isNumber && $0.isASCII }) || s.allSatisfy({ ("０"..."９").contains($0) }) { return .digit }
        if s.allSatisfy({ ($0.isASCII && $0.isLetter) || $0 == "'" }) { return .letters }
        if s.unicodeScalars.allSatisfy({ isPunct($0) }) { return .punct }
        return .text
    }
    private static func isPunct(_ u: Unicode.Scalar) -> Bool {
        switch u.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation: return true
        default: return false
        }
    }

    private mutating func finish() {
        if let b = building, !b.isEmpty { last = b }
        building = nil; buildingLetters = false
    }

    /// 上屏了 s。repeated = 这次是 z 重复上屏的（不记）
    mutating func note(_ s: String, kind k0: Kind? = nil, repeated: Bool = false) {
        if repeated { finish(); afterRepeat = true; return }
        let k = k0 ?? Self.kind(of: s)
        switch k {
        case .separator, .digit:
            finish(); afterRepeat = false
        case .punct:
            if afterRepeat { return }
            if building != nil { building! += s; buildingLetters = false }
            else { building = s }                 // 前面没有可接的（开头就是标点）：标点自成一条
        case .letters:
            afterRepeat = false
            if buildingLetters, building != nil { building! += s }
            else { finish(); building = s; buildingLetters = true }
        case .text:
            afterRepeat = false
            finish()
            let t = String(s.reversed().drop(while: { $0 == " " }).reversed())   // 英文联想词自带的空格不算
            building = t.isEmpty ? nil : t
            buildingLetters = false
        }
    }
}
