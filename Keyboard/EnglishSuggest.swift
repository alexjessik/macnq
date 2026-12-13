import Foundation

/// build-13：英文狀態的候選（單詞補全、網址開頭、郵箱域名、域名後綴）
struct EnSug {
    let show: String          // 候選欄顯示的
    let insert: String        // 點了以後輸入的
    let deleteCount: Int      // 先刪掉光標前幾個字符（單詞補全：刪掉已打的半個詞再整詞輸入）
    let learnWord: String?    // 記進 learn.json 的詞（小寫），nil = 不記
}

enum EnglishSuggest {
    /// 詞表按常用程度排好（EnglishWords.swift，12dicts 公有領域 + AGID + build-19 自編新詞 / 專有名詞）。
    /// 第一次用英文時才拆開，約 16000 個詞（build-18 及以前 9000 個）
    private static let words: [String] = EnglishWords.list
        .split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
    private static let lower: [String] = words.map { $0.lowercased() }
    /// 小寫 → 詞表裏的寫法。build-19：同一個詞既有小寫又有大寫寫法（apple / Apple）時，選過的記錄（小寫）還原成小寫那個
    private static let original: [String: String] = {
        var d: [String: String] = [:]
        for w in words {
            let l = w.lowercased()
            if d[l] == nil || w == l { d[l] = w }
        }
        return d
    }()

    // build-15：順序按用户給的常用程度：qq 163 126 gmail outlook icloud sina foxmail，再是 hotmail yahoo
    // build-26（用户 2026-10-18 待辦）：加 139.com、189.cn，放在 sina 之前
    static let mailDomains = ["qq.com", "163.com", "126.com", "gmail.com", "outlook.com",
                              "icloud.com", "139.com", "189.cn", "sina.com", "foxmail.com", "hotmail.com", "yahoo.com"]

    /// build-15：只看郵箱（光標前是 “xxx@” 或 “xxx@q” 這樣時給域名），中文狀態的數字頁等用
    static func mailOnly(before: String) -> [EnSug] {
        let tail = before.suffix(80)
        // build-37（用户 2026-11-01）：中文後面切英文直接打（沒有空格）也要出補全——中文字、全角標點也當分隔，只取光標前連續的 ASCII 段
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

    /// build-54（用户 2026-11-14）：聯想詞上屏後按 “.”，空格挪到了點後面（nianqing.␣）。這時照樣出 com net org…，
    /// 點了先刪掉這個空格再接後綴（→ nianqing.com）；不點、接着打字就當句號用，空格留着。只由鍵盤在“空格是自己挪過來的”時調用。
    static func suffixAfterMovedSpace(before: String) -> [EnSug] {
        guard before.hasSuffix(". ") else { return [] }
        let b = before.dropLast()
        let token = b.reversed().prefix(while: { !$0.isWhitespace && !$0.isNewline && $0.isASCII })
        guard token.count >= 2 else { return [] }   // 點前面要有字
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

    /// before = 光標前的文字。learned = 用户選過的詞（小寫）→ 分數
    static func suggest(before: String, learned: (String) -> [String]) -> [EnSug] {
        let tail = before.suffix(80)
        // build-37（用户 2026-11-01）：中文後面切英文直接打（沒有空格）也要出補全——中文字、全角標點也當分隔，只取光標前連續的 ASCII 段
        let token = String(tail.reversed().prefix(while: { !$0.isWhitespace && !$0.isNewline && $0.isASCII }).reversed())
        guard !token.isEmpty else { return [] }
        var out: [EnSug] = []
        var seen = Set<String>()
        func add(_ s: EnSug) { if seen.insert(s.show).inserted { out.append(s) } }

        // ① 郵箱：@ 後面的域名
        if let at = token.lastIndex(of: "@") {
            let dom = token[token.index(after: at)...].lowercased()
            if dom.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "-" }) {
                for d in mailDomains where d.hasPrefix(dom) && d.count > dom.count {
                    add(EnSug(show: d, insert: String(d.dropFirst(dom.count)), deleteCount: 0, learnWord: nil))
                }
            }
        }
        // ② 域名後綴：“xxx.” 之後（點前面要有字）
        if let dot = token.lastIndex(of: "."), dot != token.startIndex {
            let suf = token[token.index(after: dot)...]
            if suf.isEmpty || isLetters(suf) {
                let l = suf.lowercased()
                for x in suffixes where x.hasPrefix(l) && x.count > l.count {
                    add(EnSug(show: x, insert: String(x.dropFirst(l.count)), deleteCount: 0, learnWord: nil))
                }
            }
        }
        // ③ 網址開頭
        let lt = token.lowercased()
        if lt.count >= 2 {
            if lt.hasPrefix("ht") {
                for u in ["https://", "http://"] where u.hasPrefix(lt) && u.count > lt.count {
                    add(EnSug(show: u, insert: String(u.dropFirst(lt.count)), deleteCount: 0, learnWord: nil))
                }
            }
            // build-50：網址裏 “://” 之後同樣給 www.（https://ww → www.）；沒有 “://” 時 wl = lt，同以前
            let wl = lt.range(of: "://").map { String(lt[$0.upperBound...]) } ?? lt
            if wl.hasPrefix("ww"), "www.".hasPrefix(wl), wl.count < 4 {
                add(EnSug(show: "www.", insert: String("www.".dropFirst(wl.count)), deleteCount: 0, learnWord: nil))
            }
        }
        // ④ 單詞補全：整段都是字母（或 '）時；
        // build-50（用户 2026-11-10）：緊跟英文標點（. , ! ? ; : 等，沒空格）也照樣補全——取最後一個標點之後的字母段。
        // 排在 ② 域名後綴之後，所以 “xxx.n” 先出 net，再接 n 開頭的單詞；“xxx.nx” 沒後綴可配就只剩單詞。
        // 用户 2026-11-10 11:57：網址、郵箱裏也一樣補全（https://hark.com 的 hark），專用候選（域名、後綴、www.）仍排在前面。
        let wordTail = String(token.reversed().prefix(while: { $0.isASCII && ($0.isLetter || $0 == "'") }).reversed())
        let afterPunct = wordTail != token && !wordTail.isEmpty
            && token.dropLast(wordTail.count).last.map({ !$0.isLetter && !$0.isNumber }) == true
        if isWordChars(token) || (afterPunct && isWordChars(wordTail)) {
            let partial = wordTail
            let pl = partial.lowercased()
            let allUpper = partial.count >= 2 && partial == partial.uppercased()
            let firstUpper = partial.first?.isUppercase == true
            func format(_ w: String) -> String {
                // build-19：詞表裏帶大寫的（iPhone、macOS、WeChat、Windows、OK…）一律按詞表寫法輸出，不跟着改大小寫
                if w != w.lowercased() { return w }
                if allUpper { return w.uppercased() }
                if firstUpper { return w.prefix(1).uppercased() + w.dropFirst() }
                return w
            }
            var picked: [String] = []
            var pset = Set<String>()
            // build-19：按詞表寫法去重（apple 和 Apple 是兩個候選）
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
