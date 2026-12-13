import Foundation

/// build-13：英文状态的候选（单词补全、网址开头、邮箱域名、域名后缀）
struct EnSug {
    let show: String          // 候选栏显示的
    let insert: String        // 点了以后输入的
    let deleteCount: Int      // 先删掉光标前几个字符（单词补全：删掉已打的半个词再整词输入）
    let learnWord: String?    // 记进 learn.json 的词（小写），nil = 不记
}

enum EnglishSuggest {
    /// 词表按常用程度排好（EnglishWords.swift，12dicts 公有领域 + AGID + build-19 自编新词 / 专有名词）。
    /// 第一次用英文时才拆开，约 16000 个词（build-18 及以前 9000 个）
    private static let words: [String] = EnglishWords.list
        .split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
    private static let lower: [String] = words.map { $0.lowercased() }
    /// 小写 → 词表里的写法。build-19：同一个词既有小写又有大写写法（apple / Apple）时，选过的记录（小写）还原成小写那个
    private static let original: [String: String] = {
        var d: [String: String] = [:]
        for w in words {
            let l = w.lowercased()
            if d[l] == nil || w == l { d[l] = w }
        }
        return d
    }()

    // build-15：顺序按用户给的常用程度：qq 163 126 gmail outlook icloud sina foxmail，再是 hotmail yahoo
    // build-26（用户 2026-10-18 待办）：加 139.com、189.cn，放在 sina 之前
    static let mailDomains = ["qq.com", "163.com", "126.com", "gmail.com", "outlook.com",
                              "icloud.com", "139.com", "189.cn", "sina.com", "foxmail.com", "hotmail.com", "yahoo.com"]

    /// build-15：只看邮箱（光标前是 “xxx@” 或 “xxx@q” 这样时给域名），中文状态的数字页等用
    static func mailOnly(before: String) -> [EnSug] {
        let tail = before.suffix(80)
        // build-37（用户 2026-11-01）：中文后面切英文直接打（没有空格）也要出补全——中文字、全角标点也当分隔，只取光标前连续的 ASCII 段
        let token = String(tail.reversed().prefix(while: { !$0.isWhitespace && !$0.isNewline && $0.isASCII }).reversed())
        guard let at = token.lastIndex(of: "@"), at != token.startIndex else { return [] }
        let name = token[..<at]
        guard name.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "._-+".unicodeScalars.contains($0)) }) else { return [] }
        let dom = token[token.index(after: at)...].lowercased()
        guard dom.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "-") }) else { return [] }
        return mailDomains.filter { $0.hasPrefix(dom) && $0.count > dom.count }
            .map { EnSug(show: $0, insert: String($0.dropFirst(dom.count)), deleteCount: 0, learnWord: nil) }
    }
    static let suffixes = ["com", "net", "org", "edu", "gov", "cn"]

    /// build-54（用户 2026-11-14）：联想词上屏后按 “.”，空格挪到了点后面（nianqing.␣）。这时照样出 com net org…，
    /// 点了先删掉这个空格再接后缀（→ nianqing.com）；不点、接着打字就当句号用，空格留着。只由键盘在“空格是自己挪过来的”时调用。
    static func suffixAfterMovedSpace(before: String) -> [EnSug] {
        guard before.hasSuffix(". ") else { return [] }
        let b = before.dropLast()
        let token = b.reversed().prefix(while: { !$0.isWhitespace && !$0.isNewline && $0.isASCII })
        guard token.count >= 2 else { return [] }   // 点前面要有字
        return suffixes.map { EnSug(show: $0, insert: $0, deleteCount: 1, learnWord: nil) }
    }

    /// 2026-12-07（用户 00:40 / 00:47）：英文状态没打字时也给默认候选。
    /// 句首（空、换行后、. ! ? 后、中文后）给首字母大写的常用开头；句中（单词 + 空格之后）给小写常用词。点了输入词 + 空格。
    static let idleStart = ["I", "The", "I'm", "It", "This", "You", "We", "OK", "Thanks", "Hi"]
    static let idleMid = ["the", "a", "and", "to", "is", "of", "in", "it", "for", "you"]
    static func idle(before: String) -> [EnSug] {
        let tail = before.suffix(80)
        if let last = tail.last, !last.isWhitespace, !last.isNewline, last.isASCII { return [] }   // 光标紧跟英文字符：交给补全
        let body = tail.reversed().drop(while: { $0 == " " || $0 == "\t" })
        let prev = body.first
        let mid: Bool
        if let c = prev, c.isASCII, c.isLetter || c.isNumber || c == "," || c == ";" || c == ":" || c == "'" || c == "\"" || c == ")" {
            mid = tail.last == " "
        } else {
            mid = false
        }
        return (mid ? idleMid : idleStart).map { EnSug(show: $0, insert: $0 + " ", deleteCount: 0, learnWord: nil) }
    }

    private static func isLetters(_ s: Substring) -> Bool {
        s.unicodeScalars.allSatisfy { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }
    }
    private static func isWordChars(_ s: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy {
            ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) || $0 == "'"
        }
    }

    /// before = 光标前的文字。learned = 用户选过的词（小写）→ 分数
    static func suggest(before: String, learned: (String) -> [String]) -> [EnSug] {
        let tail = before.suffix(80)
        // build-37（用户 2026-11-01）：中文后面切英文直接打（没有空格）也要出补全——中文字、全角标点也当分隔，只取光标前连续的 ASCII 段
        let token = String(tail.reversed().prefix(while: { !$0.isWhitespace && !$0.isNewline && $0.isASCII }).reversed())
        guard !token.isEmpty else { return [] }
        var out: [EnSug] = []
        var seen = Set<String>()
        func add(_ s: EnSug) { if seen.insert(s.show).inserted { out.append(s) } }

        // ① 邮箱：@ 后面的域名
        if let at = token.lastIndex(of: "@") {
            let dom = token[token.index(after: at)...].lowercased()
            if dom.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "-" }) {
                for d in mailDomains where d.hasPrefix(dom) && d.count > dom.count {
                    add(EnSug(show: d, insert: String(d.dropFirst(dom.count)), deleteCount: 0, learnWord: nil))
                }
            }
        }
        // ② 域名后缀：“xxx.” 之后（点前面要有字）
        if let dot = token.lastIndex(of: "."), dot != token.startIndex {
            let suf = token[token.index(after: dot)...]
            if suf.isEmpty || isLetters(suf) {
                let l = suf.lowercased()
                for x in suffixes where x.hasPrefix(l) && x.count > l.count {
                    add(EnSug(show: x, insert: String(x.dropFirst(l.count)), deleteCount: 0, learnWord: nil))
                }
            }
        }
        // ③ 网址开头
        let lt = token.lowercased()
        if lt.count >= 2 {
            if lt.hasPrefix("ht") {
                for u in ["https://", "http://"] where u.hasPrefix(lt) && u.count > lt.count {
                    add(EnSug(show: u, insert: String(u.dropFirst(lt.count)), deleteCount: 0, learnWord: nil))
                }
            }
            // build-50：网址里 “://” 之后同样给 www.（https://ww → www.）；没有 “://” 时 wl = lt，同以前
            let wl = lt.range(of: "://").map { String(lt[$0.upperBound...]) } ?? lt
            if wl.hasPrefix("ww"), "www.".hasPrefix(wl), wl.count < 4 {
                add(EnSug(show: "www.", insert: String("www.".dropFirst(wl.count)), deleteCount: 0, learnWord: nil))
            }
        }
        // ④ 单词补全：整段都是字母（或 '）时；
        // build-50（用户 2026-11-10）：紧跟英文标点（. , ! ? ; : 等，没空格）也照样补全——取最后一个标点之后的字母段。
        // 排在 ② 域名后缀之后，所以 “xxx.n” 先出 net，再接 n 开头的单词；“xxx.nx” 没后缀可配就只剩单词。
        // 用户 2026-11-10 11:57：网址、邮箱里也一样补全（https://hark.com 的 hark），专用候选（域名、后缀、www.）仍排在前面。
        let wordTail = String(token.reversed().prefix(while: { $0.isASCII && ($0.isLetter || $0 == "'") }).reversed())
        let afterPunct = wordTail != token && !wordTail.isEmpty
            && token.dropLast(wordTail.count).last.map({ !$0.isLetter && !$0.isNumber }) == true
        if isWordChars(token) || (afterPunct && isWordChars(wordTail)) {
            let partial = wordTail
            let pl = partial.lowercased()
            let allUpper = partial.count >= 2 && partial == partial.uppercased()
            let firstUpper = partial.first?.isUppercase == true
            func format(_ w: String) -> String {
                // build-19：词表里带大写的（iPhone、macOS、WeChat、Windows、OK…）一律按词表写法输出，不跟着改大小写
                if w != w.lowercased() { return w }
                if allUpper { return w.uppercased() }
                if firstUpper { return w.prefix(1).uppercased() + w.dropFirst() }
                return w
            }
            var picked: [String] = []
            var pset = Set<String>()
            // build-19：按词表写法去重（apple 和 Apple 是两个候选）
            for w in learned(pl) where w.count > pl.count {
                let o = original[w] ?? w
                if pset.insert(o).inserted { picked.append(o) }
            }
            if picked.count < 20 {
                for (i, w) in lower.enumerated() where w.count > pl.count && w.hasPrefix(pl) {
                    if pset.insert(words[i]).inserted { picked.append(words[i]) }
                    if picked.count >= 20 { break }
                }
            }
            for w in picked {
                let f = format(w)
                add(EnSug(show: f, insert: f + " ", deleteCount: partial.count, learnWord: w.lowercased()))
            }
        }
        return out
    }
}
