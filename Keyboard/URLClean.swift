import Foundation

/// 2026-12-10（用户 21:45）：键盘自己的粘贴（常用语编辑里的「粘贴」、剪贴板记录点按上屏）和记进剪贴板记录时，去掉网址里已知的追踪参数。
/// 只在本机按固定名单删参数，其余原样（不联网、不改路径和 # 后面）；一段文字里有几个网址都处理；不是网址的文字不动；
/// 参数删光了连 ? 一起去掉。系统粘贴不经过这里。设置「粘贴时去除网址追踪参数」（cleanURL，默认开）。只用 Foundation，tools/test/urlclean 单元测试。
enum URLClean {
    /// 任何网站都删的参数（小写比较）
    static let globalKeys: Set<String> = [
        "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "ttclid", "twclid", "li_fat_id",
        "mc_cid", "mc_eid", "igshid", "igsh", "_hsenc", "_hsmi", "wt.mc_id", "ref_src", "ref_url",
        "spm", "spm_id_from", "share_source", "share_medium", "share_from", "share_plat", "share_session_id", "share_tag",
        "vd_source", "unique_k", "from_source", "is_copy_url", "is_from_webapp", "xhsshare", "sender_device", "sender_web_id",
    ]
    /// 前缀（utm_source、utm_medium……）
    static let globalPrefixes = ["utm_"]
    /// 只在这些网站删的参数（别的网站上同名参数可能有用）
    static let hostKeys: [(hosts: [String], keys: Set<String>)] = [
        (["youtube.com", "youtu.be", "open.spotify.com"], ["si"]),
        (["douyin.com", "iesdouyin.com", "toutiao.com"], ["timestamp", "tt_from"]),
        (["taobao.com", "tmall.com", "1688.com", "aliexpress.com", "alibaba.com"], ["scm"]),
    ]

    /// 网址的结尾：空白、尖括号、引号、中文标点
    private static let stop: Set<Character> = [" ", "\n", "\t", "\r", "<", ">", "\"", "'", "，", "。", "、", "；", "！", "？", "）", "】", "」", "』", "》", "“", "”", "‘", "’", "\u{3000}"]

    static func clean(_ text: String) -> String {
        guard text.contains("://") else { return text }
        var out = ""
        var i = text.startIndex
        while i < text.endIndex {
            guard let r = text.range(of: "http", options: .caseInsensitive, range: i..<text.endIndex) else { break }
            out += text[i..<r.lowerBound]
            var j = r.lowerBound
            while j < text.endIndex, !stop.contains(text[j]) { j = text.index(after: j) }
            let cand = String(text[r.lowerBound..<j])
            let low = cand.lowercased()
            if low.hasPrefix("http://") || low.hasPrefix("https://") { out += cleanURL(cand) } else { out += cand }
            i = j
        }
        out += text[i..<text.endIndex]
        return out
    }

    /// 一个网址
    static func cleanURL(_ url: String) -> String {
        var main = url, frag = ""
        if let h = url.firstIndex(of: "#") { main = String(url[..<h]); frag = String(url[h...]) }
        guard let q = main.firstIndex(of: "?") else { return url }
        let base = String(main[..<q])
        let query = String(main[main.index(after: q)...])
        let host = hostOf(base)
        let extra = hostKeys.filter { e in e.hosts.contains { host == $0 || host.hasSuffix("." + $0) } }.flatMap { $0.keys }
        let parts = query.split(separator: "&", omittingEmptySubsequences: true).map(String.init)
        let kept = parts.filter { p in
            let k = String(p.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first ?? "").lowercased()
            if globalKeys.contains(k) || extra.contains(k) { return false }
            if globalPrefixes.contains(where: { k.hasPrefix($0) }) { return false }
            return true
        }
        if kept.count == parts.count && !query.hasSuffix("&") && !query.isEmpty { return url }
        return base + (kept.isEmpty ? "" : "?" + kept.joined(separator: "&")) + frag
    }

    static func hostOf(_ base: String) -> String {
        guard let s = base.range(of: "://") else { return "" }
        var h = String(base[s.upperBound...])
        if let slash = h.firstIndex(of: "/") { h = String(h[..<slash]) }
        if let at = h.lastIndex(of: "@") { h = String(h[h.index(after: at)...]) }
        if let colon = h.lastIndex(of: ":") { h = String(h[..<colon]) }
        return h.lowercased()
    }
}
