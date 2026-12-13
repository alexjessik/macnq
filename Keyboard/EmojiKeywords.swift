import Foundation

/// 1.0.1 表情候选（设置「候选栏显示表情」，默认关，先给委托人试）。
/// 数据 = Keyboard/EmojiKeywordsData.swift（tools/gen_emoji_kw.py 从 Unicode CLDR 49 中文 emoji 关键词生成，Unicode 许可）。
/// 规则：候选词（五笔 / 拼音 / 九宫格的候选，两字以上；单字不出）完全等于某个关键词时，紧接在这个词后面插表情候选，一个词最多 2 个；
/// 表情候选只是显示和点选：不参与自动上屏、不进词频 / 学习、不影响编码提示，第一个候选永远不是表情。
/// 简体输出查 zh 表；繁体输出先查 zh_Hant 表、再查 zh 表（显示的是繁体字，原来的简体词也查）。
/// 2026-12-06：简繁用词都查简繁两份关键词（词本身、它的简体、它的繁体 toTrad），第一轮没有才查其余组合（公交车 / 公交車 / 巴士 → 🚌）。
/// 表情用系统字体显示（就是文字），不带图片。只用 Foundation，单元测试 tools/test/emojikw/main.swift。
enum EmojiKeywords {
    static let maxPerWord = 2
    private static var zhMap: [String: [String]]?
    private static var hantMap: [String: [String]]?
    private static var e14: Set<String>?
    private static var zhExact: Set<String>?, hantExact: Set<String>?

    /// iOS 15.0～15.3 没有 Emoji 14.0 的字形（同表情面板 EmojiData.e14）
    static var systemHasE14: Bool {
        if #available(iOS 15.4, *) { return true }
        return false
    }

    static func parse(_ s: String) -> [String: [String]] {
        var m: [String: [String]] = [:]
        m.reserveCapacity(6000)
        for line in s.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let tab = line.firstIndex(of: "\t") else { continue }
            let w = String(line[..<tab])
            let es = line[line.index(after: tab)...].split(separator: " ").map(String.init)
            if !w.isEmpty && !es.isEmpty { m[w] = es }
        }
        return m
    }

    private static func load() {
        if zhMap == nil { zhMap = parse(EmojiKeywordsData.zh) }
        if hantMap == nil { hantMap = parse(EmojiKeywordsData.zhHant) }
        if e14 == nil { e14 = Set(EmojiKeywordsData.e14.split(separator: " ").map(String.init)) }
        if zhExact == nil { zhExact = Set(EmojiKeywordsData.zhExact.split(separator: " ").map(String.init)) }
        if hantExact == nil { hantExact = Set(EmojiKeywordsData.hantExact.split(separator: " ").map(String.init)) }
    }

    /// 简→繁转换（键盘里设成 Engine.toTrad，即 Core s2t；测试里不设 = 不查繁体形）
    static var toTrad: ((String) -> String)?

    /// 收起键盘释放界面时（UIRelease）一起放掉，下次用到再读
    static func release() { zhMap = nil; hantMap = nil; e14 = nil; zhExact = nil; hantExact = nil }

    /// word = 候选栏上显示的词；simplified = 它的简体（繁体输出时不同，简体输出时同 word 或 nil）
    static func emojis(for word: String, simplified: String? = nil, traditional: Bool, allowE14: Bool = systemHasE14) -> [String] {
        // 1.0.1 委托人定：单字（人、心、男 …）不出表情，只有两字以上的词才出
        guard word.count >= 2 else { return [] }
        load()
        // 2026-12-06（用户：简繁用词都能出简繁词关联的表情）：词本身、它的简体、它的繁体（toTrad）各在简体（zh）和繁体（zh_Hant）
        // 两份关键词里查；繁体输出时先查繁体那份。先照旧查（第一轮）；再查其余组合（第二轮，2026-12-07 起第一轮有了也查），第一轮的排前面
        var keys: [(hant: Bool, key: String)] = []
        if traditional { keys.append((true, word)); keys.append((false, word)) } else { keys.append((false, word)) }
        if let s = simplified, s != word { keys.append((false, s)) }
        var forms = [word]
        if let s = simplified, !forms.contains(s) { forms.append(s) }
        if let t = toTrad?(word), !t.isEmpty, !forms.contains(t) { forms.append(t) }
        if let s = simplified, let t = toTrad?(s), !t.isEmpty, !forms.contains(t) { forms.append(t) }
        var more: [(hant: Bool, key: String)] = []
        for f in forms {
            for h in (traditional ? [true, false] : [false, true]) where !keys.contains(where: { $0.hant == h && $0.key == f }) {
                more.append((h, f))
            }
        }
        var out: [String] = [], seen = Set<String>()
        // 2026-12-07（用户：简繁一起检索要出齐）：第一轮有了也接着查第二轮，第一轮的排前面，每词最多 maxPerWord 个。
        // 第一轮命中的是标准名词（游泳 🏊、大笑 😄）时，第二轮只接同样是标准名的（大笑 😄 😃，不带 😂）
        var exactHit = false
        func isExact(_ k: (hant: Bool, key: String)) -> Bool { (k.hant ? hantExact : zhExact)?.contains(k.key) ?? false }
        for (round, list) in [keys, more].enumerated() {
            for k in list {
                if round == 0, isExact(k), !((k.hant ? hantMap : zhMap)?[k.key] ?? []).isEmpty { exactHit = true }
                if round == 1, exactHit, !isExact(k) { continue }
                for e in (k.hant ? hantMap : zhMap)?[k.key] ?? [] where (allowE14 || !(e14?.contains(e) ?? false)) && seen.insert(e).inserted {
                    out.append(e)
                    if out.count >= maxPerWord { return out }
                }
            }
        }
        return out
    }

    /// 显示用的排列：每个原候选后面接它的表情。返回每个显示位置对应的 (原候选下标, 表情)：
    /// 原候选 → (i, nil)；表情 → (i, "🏊")，i = 它跟着的那个原候选。同一个表情不在一屏里重复出现。
    static func arrange(words: [(shown: String, simplified: String?)], traditional: Bool, allowE14: Bool = systemHasE14,
                        limit: Int = 40) -> [(orig: Int, emoji: String?)] {
        var out: [(orig: Int, emoji: String?)] = []
        var used = Set<String>()
        for (i, w) in words.enumerated() {
            out.append((i, nil))
            guard i < limit else { continue }
            for e in emojis(for: w.shown, simplified: w.simplified, traditional: traditional, allowE14: allowE14) where used.insert(e).inserted {
                out.append((i, e))
            }
        }
        return out
    }
}
